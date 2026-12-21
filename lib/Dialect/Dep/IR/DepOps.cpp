//===- DepOps.cpp - Dep dialect ops -----------------------------*- C++ -*-===//
//
// This file is licensed under the Apache License v2.0 with LLVM Exceptions.
// See https://llvm.org/LICENSE.txt for license information.
// SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
//
//===----------------------------------------------------------------------===//

#include "fum/Dialect/Dep/IR/DepOps.h"
#include "fum/Dialect/Dep/IR/DepDialect.h"
#include "fum/Dialect/Dep/IR/ParamParse.h"
#include "fum/Dialect/Dep/Interfaces/DepOpInterfaces.h"
#include "fum/Dialect/Dep/Interfaces/DepTypeInteraces.h"
#include "mlir/IR/Attributes.h"
#include "mlir/Dialect/Arith/IR/Arith.h"
#include "mlir/Dialect/ControlFlow/IR/ControlFlowOps.h"
#include "mlir/IR/Builders.h"
#include "mlir/IR/IRMapping.h"
#include "mlir/IR/Visitors.h"
#include "llvm/ADT/STLExtras.h"
#include "llvm/Support/LogicalResult.h"

using namespace mlir;
using namespace mlir::dep;

#include "fum/Dialect/Dep/IR/DepTypes.h.inc"

#define GET_OP_CLASSES
#include "fum/Dialect/Dep/IR/DepOps.cpp.inc"

// Verify that a region contains only operations with no side effects.
static LogicalResult verifyPureRegion(Operation *op, Region &region,
                                      StringRef regionName) {
  WalkResult walkResult = region.walk([](Operation *op) {
    if (!isPure(op))
      return WalkResult::interrupt();
    if (op->hasTrait<OpTrait::HasRecursiveMemoryEffects>())
      return WalkResult::skip();
    return WalkResult::advance();
  });
  if (walkResult.wasInterrupted())
    return op->emitOpError() << "expects '" << regionName
                             << "' region to contain only pure operations";
  return success();
}

// Verify one auxiliary region of a binder operation. `inputTypes` contains
// the types of values that may be bound, in order.
template <typename OpTy>
static LogicalResult verifyDepBinderAuxRegion(OpTy op, Region &region,
                                              TypeRange inputTypes,
                                              StringRef name) {
  SmallVector<Type> parameterTypes;
  parameterTypes.reserve(inputTypes.size());
  for (auto &&[i, t] : llvm::enumerate(inputTypes)) {
    parameterTypes.push_back(t);
  }

  if (region.empty())
    return success();

  if (region.getNumArguments() != parameterTypes.size()) {
    return op.emitOpError()
           << "expects the '" << name
           << "' region to have as many arguments as "
              "bound dependent type parameters, got "
           << region.getNumArguments() << " vs " << parameterTypes.size();
  }

  for (auto &&[i, left, right] :
       llvm::enumerate(region.getArgumentTypes(), parameterTypes)) {
    if (left == right)
      continue;
    return op.emitOpError()
           << "expects '" << name
           << "' region argument types to match the bound "
              "dependent type parameters in order, mismatch at position "
           << i << ", " << left << " vs " << right;
  }

  auto yield = dyn_cast<DepYieldOp>(region.front().getTerminator());
  if (!yield)
    return op.emitOpError()
           << "expects '" << name
           << "' region blocks to be terminated with dep.yield";
  if (yield->getNumOperands() != 1 ||
      !yield->getOperand(0).getType().isInteger(1))
    return op.emitOpError() << "expects '" << name
                            << "' region blocks to yield a single i1 value";

  return verifyPureRegion(op.getOperation(), region, name);
}

template <typename OpTy>
static LogicalResult verifyDepBinderAuxRegions(OpTy op, TypeRange inputTypes) {
  if (failed(verifyDepBinderAuxRegion(op, op.getRequires(), inputTypes,
                                      "requires")))
    return failure();

  SmallVector<Type> ensuresTypes(inputTypes.begin(), inputTypes.end());

  for (const Type& t : op.getFunctionType().getResults())
    ensuresTypes.push_back(t);

  TypeRange outputTypes(ensuresTypes);

  return verifyDepBinderAuxRegion(op, op.getEnsures(), outputTypes, "ensures");
}

// Verify that types of `dep.yield` operands terminating any block in the region
// match `expectedTypes`. Emit an error message based on `expectedDescription`
// otherwise.
static LogicalResult verifyYieldedValueTypes(Region &body,
                                             TypeRange expectedTypes,
                                             StringRef expectedDescription) {
  for (Block &block : body.getBlocks()) {
    DepYieldOp yield = dyn_cast<DepYieldOp>(block.getTerminator());
    if (!yield)
      continue;
    if (yield.getNumOperands() != expectedTypes.size()) {
      return yield.emitOpError()
             << "expects the number of yielded values to match "
             << expectedDescription << ", got " << yield.getNumOperands()
             << " vs " << expectedTypes.size();
    }
    for (auto &&[i, left, right] :
         llvm::enumerate(yield.getOperandTypes(), expectedTypes)) {
      if (left == right)
        continue;
      return yield.emitOpError()
             << "expects yielded value types to match " << expectedDescription
             << ", mismatch at position " << i << ", " << left << " vs "
             << right;
    }
  }
  return success();
}

// Parses optional requires/ensures/body regions of a binder operation.
//
//   regions ::= (`requires` region)? (`ensures` region)? region?
//
// If `bodyArguments` are provided, uses those as arguments of the entry
// block of the body region.
static ParseResult
parseBinderRegions(OpAsmParser &parser, OperationState &result,
                   ArrayRef<OpAsmParser::Argument> bodyArguments = {}) {
  Region *
    requires
  = result.addRegion();
  if (succeeded(parser.parseOptionalKeyword("requires")) &&
      failed(parser.parseRegion(*requires)))
    return failure();

  Region *ensures = result.addRegion();
  if (succeeded(parser.parseOptionalKeyword("ensures")) &&
      failed(parser.parseRegion(*ensures)))
    return failure();

  Region *body = result.addRegion();
  OptionalParseResult bodyParseResult =
      parser.parseOptionalRegion(*body, bodyArguments);
  if (bodyParseResult.has_value() && failed(*bodyParseResult))
    return failure();
  return success();
}

template <typename Range, typename PrintBinding>
static void printBindsClause(OpAsmPrinter &printer, const Range &bindings,
                             PrintBinding printBinding) {
  printer.printNewline();
  printer << "binds {";
  printer.printNewline();
  printer.increaseIndent();
  bool printedOne = false;
  llvm::interleave(
      bindings,
      [&](const auto &binding) {
        printBinding(binding);
        printedOne = true;
      },
      [&] {
        printer << ',';
        printer.printNewline();
      });
  if (printedOne)
    printer.printNewline();
  printer.decreaseIndent();
  printer << '}';
  printer.printNewline();
}

static void printBinderAuxRegions(OpAsmPrinter &printer, Region &requires,
                                  Region &ensures) {
  if (!requires.empty()) {
    printer << "requires ";
    printer.printRegion(requires);
    printer.printNewline();
  }
  if (!ensures.empty()) {
    printer << "ensures ";
    printer.printRegion(ensures);
    printer.printNewline();
  }
}

LogicalResult DepFuncOp::verify() {
  if (!getBody().empty()) {
    if (getBody().getNumArguments() != getFunctionType().getNumInputs()) {
      return emitOpError()
             << "expects the 'body' region to have the same number "
                "of arguments as the function signature";
    }
    for (auto &&[i, left, right] : llvm::enumerate(
             getBody().getArgumentTypes(), getFunctionType().getInputs())) {
      if (left == right)
        continue;
      return emitOpError()
             << "expects 'body' region argument types to match function "
                "signature, mismatch at position "
             << i << ", " << left << " vs " << right;
    }

    if (failed(verifyYieldedValueTypes(
            getBody(), getFunctionType().getResults(), "function signature")))
      return failure();
  }

  return verifyDepBinderAuxRegions(*this, getFunctionType().getInputs());
}

ParseResult DepFuncOp::parse(OpAsmParser &parser, OperationState &result) {
  Builder builder = parser.getBuilder();
  StringRef keyword;
  if (succeeded(parser.parseOptionalKeyword(&keyword))) {
    result.addAttribute("sym_visibility", builder.getStringAttr(keyword));
  }

  StringAttr symbolName;
  if (failed(parser.parseSymbolName(symbolName, "sym_name", result.attributes)))
    return failure();

  SmallVector<Type> resultTypes;
  SmallVector<OpAsmParser::Argument> bodyArguments;
  if (parser.parseArgumentList(bodyArguments, OpAsmParser::Delimiter::Paren,
                               /*allowType=*/true, /*allowAttrs=*/false) ||
      parser.parseOptionalArrowTypeList(resultTypes))
    return failure();

  SmallVector<Type> inputTypes = llvm::map_to_vector(
      bodyArguments, [](OpAsmParser::Argument &arg) { return arg.type; });

  result.addAttribute("function_type", TypeAttr::get(builder.getFunctionType(
                                           inputTypes, resultTypes)));

  if (failed(parser.parseOptionalAttrDictWithKeyword(result.attributes)))
    return failure();

  return parseBinderRegions(parser, result, bodyArguments);
}

void DepFuncOp::print(OpAsmPrinter &printer) {
  printer << ' ';
  if (std::optional<StringRef> visibility = getSymVisibility()) {
    printer.printKeywordOrString(*visibility);
    printer << ' ';
  }

  printer.printSymbolName(getSymName());
  printer << '(';
  if (!getBody().empty()) {
    llvm::interleaveComma(
        getBody().getArguments(), printer.getStream(),
        [&](BlockArgument arg) { printer.printRegionArgument(arg); });
  } else {
    llvm::interleaveComma(llvm::enumerate(getFunctionType().getInputs()),
                          printer.getStream(), [&](auto input) {
                            printer << "%arg" << input.index() << ": ";
                            printer.printType(input.value());
                          });
  }
  printer << ')';
  printer.printArrowTypeList(getFunctionType().getResults());

  printer.printNewline();
  printer.printOptionalAttrDictWithKeyword(
      getOperation()->getAttrs(),
      {getSymNameAttrName().getValue(), getSymVisibilityAttrName().getValue(),
       getFunctionTypeAttrName().getValue()/*, getBindsAttrName().getValue()*/});

  printBinderAuxRegions(printer, getRequires(), getEnsures());
  if (!getBody().empty()) {
    printer.printRegion(getBody(), /*printEntryBlockArgs=*/false);
  }
}

ParseResult DepTypeConstructorOp::parse(OpAsmParser &parser,
                                        OperationState &result) {
  Builder builder = parser.getBuilder();
  StringRef visibility;
  if (succeeded(parser.parseOptionalKeyword(&visibility)))
    result.addAttribute("sym_visibility", builder.getStringAttr(visibility));

  StringAttr symbolName;
  if (parser.parseSymbolName(symbolName, "sym_name", result.attributes))
    return failure();

  SmallVector<OpAsmParser::Argument> arguments;
  if (parser.parseArgumentList(arguments, OpAsmParser::Delimiter::Paren,
                               /*allowType=*/true,
                               /*allowAttrs=*/false))
    return failure();

  SmallVector<Attribute> inputTypes = llvm::map_to_vector(
      arguments, [&](OpAsmParser::Argument &argument) -> Attribute {
        return TypeAttr::get(argument.type);
      });
  result.addAttribute("input_types", builder.getArrayAttr(inputTypes));

  if (parser.parseOptionalAttrDictWithKeyword(result.attributes))
    return failure();

  Region *
    requires
  = result.addRegion();
  if (succeeded(parser.parseOptionalKeyword("requires")) &&
      parser.parseRegion(*requires))
    return failure();

  Region *body = result.addRegion();
  if (parser.parseRegion(*body, arguments))
    return failure();
  return success();
}

LogicalResult DepPureCallOp::verify() {
  ModuleOp moduleOp = getOperation()->getParentOfType<ModuleOp>();
  Operation* calleeOp = SymbolTable::lookupSymbolIn(moduleOp, getCallee());

  if (!isa<DepFuncOp>(*calleeOp))
    return emitOpError() << "callee is not a dep.func operation";

  DepFuncOp funcOp = dyn_cast<DepFuncOp>(calleeOp);

  if (failed(verifyPureRegion(funcOp, funcOp.getRequires(), "requires")))
    return failure();

  // for now the contract is "trust me bro"
  //if (failed(verifyPureRegion(funcOp, funcOp.getBody(), "body")))
  //  return failure();

  if (failed(verifyPureRegion(funcOp, funcOp.getEnsures(), "ensures")))
    return failure();

  return success();
}

void DepTypeConstructorOp::print(OpAsmPrinter &printer) {
  printer << ' ';
  if (std::optional<StringRef> visibility = getSymVisibility()) {
    printer.printKeywordOrString(*visibility);
    printer << ' ';
  }
  printer.printSymbolName(getSymName());
  printer << '(';
  llvm::interleaveComma(
      getBody().front().getArguments(), printer.getStream(),
      [&](BlockArgument argument) { printer.printRegionArgument(argument); });
  printer << ')';

  printer.printOptionalAttrDictWithKeyword(
      getOperation()->getAttrs(),
      {getSymNameAttrName().getValue(), getSymVisibilityAttrName().getValue(),
       getInputTypesAttrName().getValue()/*, getBindsAttrName().getValue()*/});

  /*
  printBindsClause(printer, getBinds(), [&](const Attribute &binding) {
    ArrayAttr pair = cast<ArrayAttr>(binding);
    int64_t position = cast<IntegerAttr>(pair[0]).getInt();
    printer.printOperand(getBody().front().getArgument(position));
    printer << " -> " << pair[1];
  });*/
  if (!getRequires().empty()) {
    printer << "requires ";
    printer.printRegion(getRequires());
    printer.printNewline();
  }
  printer.printRegion(getBody(), /*printEntryBlockArgs=*/false);
}

LogicalResult DepTypeConstructorOp::verify() {
  //if (failed(verifyDepBinderOp(*this)))
  //  return failure();

  SmallVector<Type> inputTypes =
      llvm::map_to_vector(getInputTypes(), [](Attribute attribute) {
        return cast<TypeAttr>(attribute).getValue();
      });
  auto verifyArguments = [&](Region &region,
                             StringRef regionName) -> LogicalResult {
    if (region.getNumArguments() != inputTypes.size())
      return emitOpError()
             << "expects the '" << regionName
             << "' region to have the same number of arguments as the type "
                "constructor signature, got "
             << region.getNumArguments() << " vs " << inputTypes.size();
    for (auto &&[i, left, right] :
         llvm::enumerate(region.getArgumentTypes(), inputTypes)) {
      if (left != right)
        return emitOpError()
               << "expects '" << regionName
               << "' region argument types to match the type constructor "
                  "signature, mismatch at position "
               << i << ", " << left << " vs " << right;
    }
    return success();
  };

  if (failed(verifyArguments(getBody(), "body")))
    return failure();
  if (failed(verifyDepBinderAuxRegion(*this, getRequires(), inputTypes,
                                      "requires")))
    return failure();

  for (Block &block : getBody()) {
    DepYieldOp yield = dyn_cast<DepYieldOp>(block.getTerminator());
    if (!yield)
      return emitOpError()
             << "expects the 'body' region to be terminated with dep.yield";
    if (yield.getNumOperands() != 1 ||
        yield.getOperand(0).getType() != DependentTypeType::get(getContext()))
      return emitOpError()
             << "expects the 'body' region to yield a single !dep.type value";
  }
  return verifyPureRegion(getOperation(), getBody(), "body");
}

static LogicalResult verifyInsideTypeConstructor(Operation *op) {
  if (!op->getParentOfType<DepTypeConstructorOp>())
    return op->emitOpError()
           << "must appear inside a dep.type.constructor operation";
  return success();
}

LogicalResult DepTypeOp::verify() {
  return verifyInsideTypeConstructor(getOperation());
}

LogicalResult DepTypeSumOp::verify() {
  return verifyInsideTypeConstructor(getOperation());
}

ParseResult DepTypeProductOp::parse(OpAsmParser &parser,
                                    OperationState &result) {
  SmallVector<OpAsmParser::UnresolvedOperand> operands;
  SmallVector<StringRef> names;

  auto parseNamedElement = [&]() -> ParseResult {
    std::string name;
    if (parser.parseString(&name) || parser.parseColon() ||
        parser.parseOperand(operands.emplace_back()))
      return failure();
    names.push_back(parser.getBuilder().getStringAttr(name).getValue());
    return success();
  };

  auto parseUnnamedElement = [&]() -> ParseResult {
    if (parser.parseOperand(operands.emplace_back()))
      return failure();
    return success();
  };

  if (succeeded(parser.parseOptionalLBrace())) {
    if (parser.parseCommaSeparatedList(OpAsmParser::Delimiter::None,
                                       parseNamedElement) ||
        parser.parseRBrace())
      return failure();
  } else if (parser.parseCommaSeparatedList(OpAsmParser::Delimiter::None,
                                            parseUnnamedElement)) {
    return failure();
  }

  Type elementType = DependentTypeType::get(parser.getContext());
  result.addTypes(elementType);
  if (!names.empty())
    result.addAttribute("names", parser.getBuilder().getStrArrayAttr(names));

  if (parser.resolveOperands(operands, elementType, parser.getCurrentLocation(),
                             result.operands))
    return failure();
  return parser.parseOptionalAttrDictWithKeyword(result.attributes);
}

void DepTypeProductOp::print(OpAsmPrinter &printer) {
  ArrayAttr names = getNamesAttr();
  if (names) {
    printer << " {";
    printer.increaseIndent();
    printer.printNewline();
    llvm::interleave(
        llvm::enumerate(getSubtypes()),
        [&](auto element) {
          printer << names[element.index()] << ": ";
          printer.printOperand(element.value());
        },
        [&] {
          printer << ',';
          printer.printNewline();
        });
    printer.decreaseIndent();
    printer.printNewline();
    printer << '}';
  } else {
    printer << ' ';
    llvm::interleaveComma(
        getSubtypes(), printer.getStream(),
        [&](Value operand) { printer.printOperand(operand); });
  }
  printer.printOptionalAttrDictWithKeyword(getOperation()->getAttrs(),
                                           {getNamesAttrName().getValue()});
}

LogicalResult DepTypeProductOp::verify() {
  if (failed(verifyInsideTypeConstructor(getOperation())))
    return failure();
  ArrayAttr names = getNamesAttr();
  if (names && names.size() != getSubtypes().size())
    return emitOpError() << "expects 'names' to have " << getSubtypes().size()
                         << " entries, but got " << names.size();
  return success();
}

DependentBitVectorType mapDepType(const std::map<std::string, std::string>& mapping, DependentBitVectorType t)
{
  if (mapping.find(t.getWidth().str()) != mapping.end())
    return DependentBitVectorType::get(t.getContext(), mapping.at(t.getWidth().str()));

  return t;
}

enum class RequiresEnsures
{
  requiresFromCall, // generated from unwrapping dep.call
  ensuresFromCall,
  requiresLocal, // from our own function's regions
  ensuresLocal
};

static void mapTypeParameters(const std::map<std::string, std::string>& mapping, Operation* op)
{
  // map types for inputs to op
  for (Value operand : op->getOperands())
    if (isa<DependentBitVectorType>(operand.getType()))
      operand.setType(mapDepType(mapping, dyn_cast<DependentBitVectorType>(operand.getType())));

  // map types for outputs from op
  for (OpResult result : op->getResults())
  {
    if (isa<DependentBitVectorType>(result.getType()))
    {
      Value newValue = result;
      newValue.setType(mapDepType(mapping, dyn_cast<DependentBitVectorType>(newValue.getType())));
    }
  }

  // do the same for operation attrbutes
  SmallVector<NamedAttribute> newAttributes;
  for (const NamedAttribute& attr : op->getAttrDictionary())
  {
    const auto& name = attr.getName();
    const auto& value = attr.getValue();
    if (isa<TypeAttr>(value) &&
        isa<DependentBitVectorType>(dyn_cast<TypeAttr>(value).getValue()))
    {
      DependentBitVectorType attrType = dyn_cast<DependentBitVectorType>(dyn_cast<TypeAttr>(value).getValue());
      newAttributes.emplace_back(
        name,
        TypeAttr::get(mapDepType(mapping, attrType))
      );
    }
  }

  op->setAttrs(newAttributes);
}

static LogicalResult unwrapContractBlocksUnderMap(
    IRMapping& map,
    const std::map<std::string, std::string>& paramMap,
    IRRewriter& rewriter,
    Block& block,
    RequiresEnsures region)
{
  for (Operation& op : block)
  {
    Operation* newOp = op.clone(map);
    mapTypeParameters(paramMap, newOp);

    // we've got to the end of the block.
    // we wish to replace the comparison this assert is tethered
    // to with a binder.
    if (isa<DepYieldOp>(newOp))
    {
      DepYieldOp yieldOp = dyn_cast<DepYieldOp>(newOp);
      if ((!yieldOp.getOperands().size()) == 1)
        return emitError(yieldOp.getLoc()) << "yield op in contract block must have a single Boolean output";

      Operation* cmpOp = yieldOp.getOperands()[0].getDefiningOp();
      // if we have a compare equal for our result, we can bind
      // if not, we are content with an assert for now
      if (isa<arith::CmpIOp>(cmpOp) && dyn_cast<arith::CmpIOp>(cmpOp).getPredicate() == arith::CmpIPredicate::eq)
      {
        Value lhs = cmpOp->getOperand(0);
        Value rhs = cmpOp->getOperand(1);
        Operation* lhsOp = lhs.getDefiningOp();
        Operation* rhsOp = rhs.getDefiningOp();

        if (lhsOp && isa<DepGetParamOp>(lhsOp))
        {
          rewriter.create<DepBind>(rewriter.getUnknownLoc(), TypeAttr::get(dyn_cast<DepGetParamOp>(lhsOp).getDepType()), rhs);
        }

        else if (rhsOp && isa<DepGetParamOp>(rhsOp))
        {
          rewriter.create<DepBind>(rewriter.getUnknownLoc(), TypeAttr::get(dyn_cast<DepGetParamOp>(rhsOp).getDepType()), lhs);
        }
      }

      switch (region)
      {
        case RequiresEnsures::requiresFromCall:
          rewriter.replaceOp(yieldOp, dep::DepCallRequiresOp::create(rewriter, yieldOp->getLoc(),
              yieldOp.getOperands()[0], "condition check failure"));
          break;

        case RequiresEnsures::ensuresFromCall:
          rewriter.replaceOp(yieldOp, dep::DepCallEnsuresOp::create(rewriter, yieldOp->getLoc(),
              yieldOp.getOperands()[0], "condition check failure"));
          break;

        case RequiresEnsures::requiresLocal:
          rewriter.replaceOp(yieldOp, dep::DepLocalRequiresOp::create(rewriter, yieldOp->getLoc(),
              yieldOp.getOperands()[0], "condition check failure"));
          break;

        case RequiresEnsures::ensuresLocal:
          rewriter.replaceOp(yieldOp, dep::DepLocalEnsuresOp::create(rewriter, yieldOp->getLoc(),
              yieldOp.getOperands()[0], "condition check failure"));
          break;
      }
    }
    else
      rewriter.insert(newOp);
  }

  return success();
}

// takes the preconditions and postconditions of a function (requires/ensures)
// and places them around the callsite.
// Where possible, this introduces bindings (which can be used across the whole
// of the rest of the callsite body to do typechecking with)
LogicalResult extractContractFromCall(Operation* callOp, IRRewriter& builder)
{
  if (!isa<DepCallOp>(callOp))
    return failure();

  DepCallOp op = dyn_cast<DepCallOp>(callOp);
  ModuleOp moduleOp = callOp->getParentOfType<ModuleOp>();

  // the operation referenced by the call
  Operation* calleeOp =
    SymbolTable::lookupSymbolIn(moduleOp, op.getCallee());

  if (!isa<DepFuncOp>(*calleeOp))
    return emitError(callOp->getLoc()) << "callee is not a dep.func operation";

  DepFuncOp funcOp = dyn_cast<DepFuncOp>(calleeOp);

  // if we have a requires block
  if (funcOp.getRequires().getBlocks().size())
  {
    Block& requiresBlock = funcOp.getRequires().front();
    IRMapping map;
    // more MLIR way to do this?
    std::map<std::string, std::string> paramMap;
    // map the block arguments to the call arguments
    for (int i=0; i < op.getOperands().size(); ++i)
    {
      map.map(requiresBlock.getArgument(i), op.getOperands()[i]);
      // now map from function-local parameter names to the
      // names used at the callsite (necessary for deduplication under CSE)
      if (isa<DependentBitVectorType>(op.getOperands()[i].getType()))
      {
        DependentBitVectorType srcType =
          dyn_cast<DependentBitVectorType>(requiresBlock.getArgument(i).getType());
        DependentBitVectorType targetType =
          dyn_cast<DependentBitVectorType>(op.getOperands()[i].getType());
        paramMap[srcType.getWidth().str()] = targetType.getWidth();
      }
    }

    // now insert the operations in the requires block under the map
    builder.setInsertionPoint(op);
    if (failed(unwrapContractBlocksUnderMap(map, paramMap, builder, requiresBlock, RequiresEnsures::requiresFromCall)))
      return failure();
  }

  // if we have an ensures block
  if (funcOp.getEnsures().getBlocks().size())
  {
    Block& ensuresBlock = funcOp.getEnsures().front();
    IRMapping map;
    std::map<std::string, std::string> paramMap;
    // map the block arguments to the call arguments
    for (int i=0; i < op.getOperands().size(); ++i)
    {
      map.map(ensuresBlock.getArguments()[i], op.getOperands()[i]);
      if (isa<DependentBitVectorType>(op.getOperands()[i].getType()))
      {
        DependentBitVectorType srcType =
          dyn_cast<DependentBitVectorType>(ensuresBlock.getArgument(i).getType());
        DependentBitVectorType targetType =
          dyn_cast<DependentBitVectorType>(op.getOperands()[i].getType());
        paramMap[srcType.getWidth().str()] = targetType.getWidth();
      }
    }

    for (int i=0; i < op.getResults().size(); ++i)
    {
      map.map(ensuresBlock.getArguments()[i+op.getNumOperands()], op.getResults()[i]);
      if (isa<DependentBitVectorType>(op.getResults()[i].getType()))
      {
        DependentBitVectorType srcType =
          dyn_cast<DependentBitVectorType>(ensuresBlock.getArgument(i+op.getNumOperands()).getType());
        DependentBitVectorType targetType =
          dyn_cast<DependentBitVectorType>(op.getResults()[i].getType());
        paramMap[srcType.getWidth().str()] = targetType.getWidth();
      }
    }

    // now insert the operations in the ensures block under the map
    builder.setInsertionPointAfter(op);
    if (failed(unwrapContractBlocksUnderMap(map, paramMap, builder, ensuresBlock, RequiresEnsures::ensuresFromCall)))
      return failure();
  }

  return success();
}

LogicalResult normaliseFunction(Operation* funcOp, IRRewriter& rewriter)
{
  if (!isa<DepFuncOp>(funcOp))
    return failure();

  DepFuncOp op = dyn_cast<DepFuncOp>(funcOp);

  if (op.getRequires().getBlocks().size())
  {
    Block& requiresBlock = op.getRequires().front();
    IRMapping map;

    for (int i=0; i < op.getBody().getArguments().size(); ++i)
    {
      if (requiresBlock.getArgument(i).getType() != op.getBody().getArgument(i).getType())
        return emitError(funcOp->getLoc()) << "cannot rename dependent parameters within a dep.func op";

      map.map(requiresBlock.getArgument(i), op.getBody().getArgument(i));
    }

    rewriter.setInsertionPointToStart(&op.getBody().front());
    if (failed(unwrapContractBlocksUnderMap(map, {}, rewriter, requiresBlock, RequiresEnsures::requiresLocal)))
      return failure();
  }

  if (op.getEnsures().getBlocks().size())
  {
    Block& ensuresBlock = op.getEnsures().front();
    IRMapping map;

    for (int i=0; i < op.getBody().getArguments().size(); ++i)
    {
      if (ensuresBlock.getArgument(i).getType() != op.getBody().getArgument(i).getType())
        return emitError(funcOp->getLoc()) << "cannot rename dependent parameters within a dep.func op";

      map.map(ensuresBlock.getArgument(i), op.getBody().getArgument(i));
    }

    for (int i=0; i < funcOp->getResults().size(); ++i)
    {
      map.map(ensuresBlock.getArguments()[i+funcOp->getNumOperands()], funcOp->getResults()[i]);
    }

    // set the insertion point just before the yield op
    rewriter.setInsertionPoint(&op.getBody().back().back());

    if (failed(unwrapContractBlocksUnderMap(map, {}, rewriter, ensuresBlock, RequiresEnsures::ensuresLocal)))
      return failure();
  }

  return success();
}

/* This section provides the facts that are emitted by each of the bitvector
 * assembly operations, for use in the dependent typechecking phase
 */

LogicalResult BitvectorConcatOp::createCondition(OpBuilder& builder)
{
  return success();
}

LogicalResult BitvectorConcatOp::createFact(OpBuilder& builder)
{
	/* e.g
	 * %c = concat %v1, %v2 : bv<"N">, bv<"M"> -> bv<"X">
	 * introduces
	 * %N = dep.get_param %v1
	 * %M = dep.get_param %v2
	 * %X = arith.addi %N, %M : i64
	 * */

  Type i64 = builder.getI64Type();
  Value lhsWidth = DepGetParamOp::create(builder, getLoc(), i64, getV1().getType());
  Value rhsWidth = DepGetParamOp::create(builder, getLoc(), i64, getV2().getType());

  Value binder = arith::AddIOp::create(builder, getLoc(), i64, lhsWidth, rhsWidth);

  DepBind::create(builder, getLoc(), getResult().getType(), binder);
 
	return success();
}

LogicalResult BitvectorZextOp::createCondition(OpBuilder& builder)
{
  Value paramWidth = DepGetParamOp::create(builder, getLoc(), getValue().getType());
  Value assert = arith::CmpIOp::create(builder, getLoc(), arith::CmpIPredicate::uge, getOutWidth(), paramWidth);

  builder.create<DepCallRequiresOp>(getLoc(), assert, "zero-extend width must be greater than original");

  return success();
}

LogicalResult BitvectorZextOp::createFact(OpBuilder& builder)
{
  Type i64 = builder.getI64Type();
  DepBind::create(builder, getLoc(), getResult().getType(), getOutWidth());

  return success();
}

LogicalResult BitvectorZerosOp::createCondition(OpBuilder& builder)
{
  return success();
}

LogicalResult BitvectorZerosOp::createFact(OpBuilder& builder)
{
  DepBind::create(builder, getLoc(), getResult().getType(), getOutWidth());
  return success();
}

LogicalResult BitvectorOnesOp::createCondition(OpBuilder& builder)
{
  return success();
}

LogicalResult BitvectorOnesOp::createFact(OpBuilder& builder)
{
  DepBind::create(builder, getLoc(), getResult().getType(), getOutWidth());
  return success();
}

LogicalResult BitvectorEmptyOp::createCondition(OpBuilder& builder)
{
  return success();
}

LogicalResult BitvectorEmptyOp::createFact(OpBuilder& builder)
{
  return success();
}

LogicalResult BitvectorFromIntOp::createCondition(OpBuilder& builder)
{
  return success();
}

LogicalResult BitvectorFromIntOp::createFact(OpBuilder& builder)
{
  Type intType = getOutWidth().getType();

  int width = 64; // default
  if (isa<IntegerType>(intType))
    width = dyn_cast<IntegerType>(intType).getWidth();

  Value widthValue = arith::ConstantIntOp::create(builder, getLoc(), builder.getI64Type(), width);
  DepBind::create(builder, getLoc(), getResult().getType(), widthValue);

  return success();
}

LogicalResult DepUnify::createFact(OpBuilder& builder)
{
  return success();
}

// create code to assert that the input param is equal to the output param
LogicalResult DepUnify::createCondition(OpBuilder& builder)
{/*
  Type i64 = builder.getI64Type();
  Value inputParam = DepGetParamOp::create(builder, getLoc(), i64, getIn().getType());

  Value outputParam;
  StringRef bitvectorParam = dyn_cast<DependentBitVectorType>(getResult().getType()).getWidth();
  if (param_parser::expandParamToMLIR(bitvectorParam, outputParam, builder, getLoc()).failed())
    return failure();

  Value assert = arith::CmpIOp::create(builder, getLoc(), arith::CmpIPredicate::eq, inputParam, outputParam);
  cf::AssertOp::create(builder, getLoc(), assert, "failed to unify dependent type parameters!");*/
  return success();
}
