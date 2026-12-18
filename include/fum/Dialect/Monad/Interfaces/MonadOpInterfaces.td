//===- MonadOpInterfaces.td - Monad op interfaces ----------*- tablegen -*-===//
//
// This file is licensed under the Apache License v2.0 with LLVM Exceptions.
// See https://llvm.org/LICENSE.txt for license information.
// SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
//
//===----------------------------------------------------------------------===//

#ifndef FUM_DIALECT_MONAD_INTERFACES_MONADOPINTERFACES_TD
#define FUM_DIALECT_MONAD_INTERFACES_MONADOPINTERFACES_TD

include "mlir/IR/Interfaces.td"

def MonadDoTerminatorOpInterface : OpInterface<"MonadDoTerminatorOpInterface"> {
  let description = [{
    Terminators that may end a block of a `monad.do`. Only operations that
    implement this interface are accepted there.
  }];
  let cppNamespace = "::mlir::monad";

  let verify = [{
    if (!$_op->template hasTrait<::mlir::OpTrait::IsTerminator>())
      return $_op->emitOpError()
             << "implements MonadDoTerminatorOpInterface but is not a "
                "terminator";
    return ::mlir::success();
  }];
}

#endif // FUM_DIALECT_MONAD_INTERFACES_MONADOPINTERFACES_TD
