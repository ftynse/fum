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
    getOperation()->walk([](Operation* op)
      {
        if (isa<DepCallOp>(op))
        {
          IRRewriter rewriter(op);
          extractContractFromCall(op, rewriter);
        }
      });

    WalkResult extractResult = getOperation()->walk([](Operation* op)
      {
        // in the previous step we introduced some yields for assertions.
        // change these into asserts.
        if (isa<DepYieldOp>(op) && op->getNextNode())
        {
          IRRewriter rewriter(op);
          rewriter.replaceOp(op, cf::AssertOp::create(rewriter, op->getLoc(),
                dyn_cast<DepYieldOp>(op).getOperands()[0], "condition check failure"));
        }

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
    
    // now we have extracted all the conditions and facts, we can 
    // replace bound parameters with their proper expressions
    // TODO: make replacements only happen within a single region
 /* 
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
        // is there a better way to do this comparison?
        else if (op->getName().getStringRef() == DepGetParamOp::getOperationName())
        {
          DependentBitVectorType type = dyn_cast<DepGetParamOp>(*op).getDepType();
          if (replacements.find(type) == replacements.end())
          {
            return WalkResult::advance();
          }

          IRRewriter rw(op);
          rw.replaceOp(op, ValueRange{replacements.at(type)});
        }

        return WalkResult::advance();
      });*/

    if (extractResult.wasInterrupted())
      return signalPassFailure();
  }
};

} // namespace

} // namespace mlir::dep
