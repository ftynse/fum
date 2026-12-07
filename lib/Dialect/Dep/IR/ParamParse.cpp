//===- ParamParse.cpp - String parsing for dependent parameters----*- C++ -*-===//
//
// This file is licensed under the Apache License v2.0 with LLVM Exceptions.
// See https://llvm.org/LICENSE.txt for license information.
// SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
//
//===----------------------------------------------------------------------===//

#include "fum/Dialect/Dep/IR/ParamParse.h"

#include <stack>
#include <variant>

#include "fum/Dialect/Dep/IR/DepOps.h"
#include "llvm/ADT/StringExtras.h"
#include "llvm/Support/LogicalResult.h"
#include "mlir/IR/Attributes.h"
#include "mlir/Dialect/Arith/IR/Arith.h"

using namespace llvm;

namespace mlir::dep::param_parser {

enum class Op { plus };
using TypeVar = StringAttr;
using ParseTerm = std::variant<TypeVar, Op>;
using RPNParse = SmallVector<ParseTerm>;

static LogicalResult lexParam(StringRef param, SmallVector<ParseTerm>& lexResult, MLIRContext* ctx)
{
  SmallVector<ParseTerm> result;

  std::string varName;
  for (int i=0; i < param.size(); ++i)
  {
    char ch = param[i];
    if (!(isalnum(ch) || ch == '+'))
      return failure();

    if (ch == '+')
    {
      result.emplace_back(StringAttr::get(ctx, StringRef(varName)));
      result.emplace_back(Op::plus);
      varName.clear();
    }
    else
    {
      varName += ch;
    }
  }

  if (!varName.empty())
    result.emplace_back(StringAttr::get(ctx, StringRef(varName)));

  lexResult = result;
  return success();
}

static LogicalResult parseDepParam(StringRef param, RPNParse& result, MLIRContext* ctx)
{
  SmallVector<ParseTerm> lexedParam;
  if (lexParam(param, lexedParam, ctx).failed())
    return failure();

  std::stack<Op> operatorStack;

  // reduced shunting-yard algorithm with no parenthesis
  RPNParse outputParse;
  for (auto token : lexedParam)
  {
    if (std::holds_alternative<TypeVar>(token))
      outputParse.emplace_back(std::get<TypeVar>(token));

    if (std::holds_alternative<Op>(token))
      operatorStack.emplace(std::get<Op>(token));
  }

  while (operatorStack.size())
  {
    outputParse.emplace_back(operatorStack.top());
    operatorStack.pop();
  }

  result = outputParse;

  return success();
}


LogicalResult expandParamToMLIR(StringRef param, Value& unifyWithOut, OpBuilder& builder, Location loc)
{
  RPNParse parsedParam;
  if (parseDepParam(param, parsedParam, builder.getContext()).failed())
    return failure();

  // we generate MLIR to calculate the output of the param e.g.
  // param = "M+N"
  // %M = dep.get_param : !bitvector<"M"> -> i64
  // %N = dep.get_param : !bitvector<"N"> -> i64
  // %unify_with = arith.addi %M, %N : i64
 
  std::stack<Value> valueStack;
  Type i64 = builder.getI64Type();

  for (auto token : parsedParam)
  {
    if (std::holds_alternative<TypeVar>(token))
    {
      DependentBitVectorType typeForParam =
        DependentBitVectorType::get(builder.getContext(), std::get<TypeVar>(token));

      valueStack.emplace(DepGetParamOp::create(builder, loc, i64, typeForParam));
    }
    if (std::holds_alternative<Op>(token))
    {
      if (valueStack.size() < 2)
        return failure();

      Value op1 = valueStack.top();
      valueStack.pop();
      Value op2 = valueStack.top();
      valueStack.pop();
      valueStack.emplace(arith::AddIOp::create(builder, loc, i64, op1, op2));
    }
  }

  if (!(valueStack.size() == 1))
    return failure();

  unifyWithOut = valueStack.top();

  return success();
}

} // namespace mlir::dep::param_parser
