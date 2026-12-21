//===- DepPasses.cpp - Dep passes -------------------------------*- C++ -*-===//
//
// This file is licensed under the Apache License v2.0 with LLVM Exceptions.
// See https://llvm.org/LICENSE.txt for license information.
// SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
//
//===----------------------------------------------------------------------===//
#include "mlir/Transforms/Passes.h"
#include "fum/Dialect/Dep/Interfaces/DepOpInterfaces.h"
#include "fum/Dialect/Dep/Interfaces/DepTypeInteraces.h"
#include "mlir/Analysis/SliceAnalysis.h"
#include "mlir/Dialect/Arith/IR/Arith.h"
#include "mlir/Dialect/ControlFlow/IR/ControlFlow.h"
#include "mlir/Dialect/ControlFlow/IR/ControlFlowOps.h"
#include "mlir/Dialect/Func/IR/FuncOps.h"
#include "mlir/IR/IRMapping.h"
#include "mlir/IR/Matchers.h"
#include "mlir/IR/PatternMatch.h"
#include "mlir/Pass/PassManager.h"
#include "mlir/Rewrite/FrozenRewritePatternSet.h"
#include "mlir/Transforms/GreedyPatternRewriteDriver.h"

#include "fum/Dialect/Dep/Transforms/Passes.h"

namespace mlir::dep {
#define GEN_PASS_DEF_DEPTYPECHECKPASS
#define GEN_PASS_DEF_DEPTYPEEXTRACTPASS
#define GEN_PASS_DEF_DEPBINDPASS
#define GEN_PASS_DEF_DEPSTRIPCHECKPASS

#include "fum/Dialect/Dep/Transforms/Passes.h.inc"

namespace {

// better place to put this comparison?
// used only for std::map
struct DependentBitVectorTypeCompare
{
  bool operator()(const DependentBitVectorType& bv1, const DependentBitVectorType& bv2) const
  {
    return bv1.getWidth() < bv2.getWidth();
  }
};

class DepTypeExtractPass
    : public dep::impl::DepTypeExtractPassBase<DepTypeExtractPass> {
  void runOnOperation() override {
    WalkResult unfoldResult = getOperation()->walk([](Operation* op)
      {
        if (isa<DepCallOp>(op))
        {
          IRRewriter rewriter(op);
          if (failed(extractContractFromCall(op, rewriter)))
            return WalkResult::interrupt();
        }

        return WalkResult::advance();
      });

    if (unfoldResult.wasInterrupted())
      return signalPassFailure();

    WalkResult extractResult = getOperation()->walk([](Operation* op)
      {
        if (op->getRegisteredInfo() && op->getRegisteredInfo()->hasInterface<DepFactInterface>())
        {
          DepFactInterface opInterface = dyn_cast<DepFactInterface>(op);
          OpBuilder rewriter(op);
          if (opInterface.createCondition(rewriter).failed())
            return WalkResult::interrupt();

          if (opInterface.createFact(rewriter).failed())
            return WalkResult::interrupt();
        }
        return WalkResult::advance();
      });

    if (extractResult.wasInterrupted())
      return signalPassFailure();

    WalkResult funcNormaliseResult = getOperation()->walk([](Operation* op)
      {
        if (isa<DepFuncOp>(op))
        {
          IRRewriter rewriter(op);
          if (failed(normaliseFunction(op, rewriter)))
            return WalkResult::interrupt();
        }
        return WalkResult::advance();
      });

    if (funcNormaliseResult.wasInterrupted())
      return signalPassFailure();
  }
};

class DepBindPass
    : public dep::impl::DepBindPassBase<DepBindPass> {
  void runOnOperation() override {
    std::map<DependentBitVectorType, Value, DependentBitVectorTypeCompare> replacements;
    WalkResult bindResult = getOperation()->walk([&](Operation* op)
      {
        IRRewriter rw(op);
        // add a new binding to the context
        if (op->getName().getStringRef() == DepBind::getOperationName())
        {
          DependentBitVectorType type = dyn_cast<DepBind>(*op).getLhs();
          replacements[type] = dyn_cast<DepBind>(*op).getSsaValue();
          rw.eraseOp(op);
        }
        else if (isa<DepGetParamOp>(op))
        {
          DependentBitVectorType type = dyn_cast<DepGetParamOp>(*op).getDepType();
          // check if the type is bound to a parameter calculation
          if (replacements.find(type) == replacements.end())
            return WalkResult::advance();

          // check if the parameter calculation bound is within the block
          if (replacements.at(type).getParentBlock() != op->getBlock())
            return WalkResult::advance();

          IRRewriter rw(op);
          rw.replaceOp(op, ValueRange{replacements.at(type)});
        }

        return WalkResult::advance();
      });

    if (bindResult.wasInterrupted())
      return signalPassFailure();
  }
};

class DepStripCheckPass
    : public dep::impl::DepStripCheckPassBase<DepStripCheckPass> {
  void runOnOperation() override {
    // we can eliminate call_requires operations within a function which are
    // already satisfied by the preconditions of the function.
    // We tell this by running CSE, and observing they have the same value
    Value localRequiresAssert;
    getOperation()->walk([&](Operation* op)
      {
        if (isa<DepLocalRequiresOp>(op))
          localRequiresAssert = op->getOpOperand(0).get();

        if (isa<DepCallRequiresOp>(op) &&
            localRequiresAssert.getParentBlock() == op->getBlock() &&
            localRequiresAssert == op->getOperand(0)
            )
        {
          IRRewriter rewriter(op);
          rewriter.eraseOp(op);
        }
      });

    // get rid of call_ensures and local_requires operations
    getOperation()->walk([](Operation* op)
      {
        if (isa<DepCallEnsuresOp>(op))
        {
          IRRewriter rewriter(op);
          rewriter.eraseOp(op);
        }
        if (isa<DepLocalRequiresOp>(op))
        {
          IRRewriter rewriter(op);
          rewriter.eraseOp(op);
        }
      });
  }
};

} // namespace

} // namespace mlir::dep
