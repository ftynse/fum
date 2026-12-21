//===- DepPasses.td - Dep dialect passes -------------------*- tablegen -*-===//
//
// This file is licensed under the Apache License v2.0 with LLVM Exceptions.
// See https://llvm.org/LICENSE.txt for license information.
// SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
//
//===----------------------------------------------------------------------===//

#ifndef DEP_PASS
#define DEP_PASS

include "mlir/Pass/PassBase.td"

def DepTypeExtractPass : Pass<"dependent-extract"> {
  let summary = "Add the axioms and condition checks used in dependent type checking to the IR";
  let dependentDialects = [
    "::mlir::arith::ArithDialect",
    "::mlir::cf::ControlFlowDialect"
  ];
}

def DepBindPass : Pass<"dependent-bind"> {
  let summary = "Eliminate the bind operations introduced above by substituting the bound values";
  let dependentDialects = [
    "::mlir::arith::ArithDialect",
    "::mlir::cf::ControlFlowDialect"
  ];
}

def DepStripCheckPass : Pass<"dependent-check-erase"> {
  let summary = "Strip unnecessary checks after typechecking, local precondition checks (which are checked outside) and external postcondition checks (which are checked inside)";
  let dependentDialects = [
    "::mlir::arith::ArithDialect",
    "::mlir::cf::ControlFlowDialect"
  ];
}

#endif // DEP_PASS
