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
    Terminators that may end a block of a `monad.do`.
  }];
  let cppNamespace = "::mlir::monad";

  let verify = [{
    static_assert(ConcreteOp::template hasTrait<::mlir::OpTrait::IsTerminator>(),
                  "MonadDoTerminatorOpInterface must only be attached to "
                  "terminators");
    return ::mlir::success();
  }];
}

#endif // FUM_DIALECT_MONAD_INTERFACES_MONADOPINTERFACES_TD
