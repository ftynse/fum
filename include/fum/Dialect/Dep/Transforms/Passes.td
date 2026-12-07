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

def DepTypeCheckPass : Pass<"dependent-type-check"> {
  let summary = "Perform type-checking of dependent types and report errors";
  let dependentDialects = [
    "::mlir::func::FuncDialect",
    "::mlir::arith::ArithDialect"
  ];
}

def DepTypeExtractPass : Pass<"dependent-extract"> {
  let summary = "Add the axioms and condition checks used in dependent type checking to the IR";
  let dependentDialects = [
    "::mlir::arith::ArithDialect",
    "::mlir::cf::ControlFlowDialect"
  ];
}


#endif // DEP_PASS
