//===- DepOpInterfaces.td ----------------------------------*- tablegen -*-===//
//
// Part of the LLVM Project, under the Apache License v2.0 with LLVM Exceptions.
// See https://llvm.org/LICENSE.txt for license information.
// SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
//
//===----------------------------------------------------------------------===//
//
// Interfaces for operations working with dependent types, e.g., binding
// values to type parameters.
//
//===----------------------------------------------------------------------===//

include "mlir/IR/Interfaces.td"

def DepFactInterface : OpInterface<"DepFactInterface"> {
  let description = [{
    Operations implementing this interface may bind SSA values to type
    parameters used in dependent types.
  }];

  let cppNamespace = "::mlir::dep";

  let methods = [
	InterfaceMethod<
      /*desc=*/[{
          Gives an operation encoding the invariant of the dependent operation.
		  This is used as a fact to prove dependent type equality.
		  For example, a concatenation of two bitvectors with parameters N, M,
		  producing an output bitvector with type X, would introduce the operation
			  ```
			  %X = arith.addi %N, %M : i64
			  ```
		}],
      /*returnType=*/"::llvm::LogicalResult",
      /*name=*/"createFact",
      /*arguments=*/(ins "::mlir::OpBuilder&" : $builder)
	>,
  InterfaceMethod<
      /*desc=*/[{,
        Gives an operation encoding the (pre)conditions required on an operation.
	  }],
      /*returnType=*/"::llvm::LogicalResult",
      /*name=*/"createCondition",
      /*arguments=*/(ins "::mlir::OpBuilder&" : $builder)
	>
  ];
}
