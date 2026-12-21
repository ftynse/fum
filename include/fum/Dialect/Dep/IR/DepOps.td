//===- DepOps.td - Dep dialect ops -------------------------*- tablegen -*-===//
//
// This file is licensed under the Apache License v2.0 with LLVM Exceptions.
// See https://llvm.org/LICENSE.txt for license information.
// SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
//
//===----------------------------------------------------------------------===//

#ifndef DEP_OPS
#define DEP_OPS

include "fum/Dialect/Dep/IR/DepTypes.td"
include "fum/Dialect/Dep/Interfaces/DepOpInterfaces.td"

include "mlir/Interfaces/InferTypeOpInterface.td"
include "mlir/Interfaces/SideEffectInterfaces.td"
include "mlir/IR/BuiltinAttributeInterfaces.td"
include "mlir/IR/OpAsmInterface.td"
include "mlir/Interfaces/InferIntRangeInterface.td"
include "mlir/IR/SymbolInterfaces.td"

def DepFuncOp : Dep_Op<"func", [
    IsolatedFromAbove,
    Symbol,
    SymbolName,
    SymbolVisibility]> {
  let summary = "Function accepting dependent types";
  let description = [{
    Represents a function operating on dependent types and serving as a scope
    for binding values into type parameters. The arguments of the function
    may use dependent types.
	The dependent parameters are not explicit; instead they are introduced
	during lowering.

    ```mlir
    dep.func @allowed(%A: !dep.bitvector<"szA">)
    -> !dep.bitvector<"szA">
    ```

    Functions may have a body, in which case the value names introduced in the
    signature are visible directly in it, or be body-less declarations.

    Additionally, such functions may establish contracts between values used as
    dependent type parameters. The `requires` region specifies the pre-condition
    as a single-block region containing only pure operations and yielding an
    `i1` value that indicates whether the pre-condition is satisfied. The
    `ensures` region specifies the post-condition guaranteed by the function
    as a similar block. For example, the function definition above may require
    the bitvector width to be positive as:

    ```mlir
    dep.func @allowed(%A: !dep.bitvector<"szA">)
    -> !dep.bitvector<"szA">
    requires {
    ^bb0(%arg0: i32):
      %c0 = arith.constant 0 : i32
      %okay = arith.cmpi gt, %arg0, %c0 : i32
      dep.yield %okay : i1
    }
    ```

    Note that these single-block regions must have the explicit block header.
    Their blocks have as arguments all the values from the function signature
    that are bound to dependent type parameters by the `binds` clause, in the
    same order as they appear in the signature (the clause itself may list them
    in a different order).
  }];
  let arguments = (ins
    SymbolNameAttr:$sym_name,
    TypeAttrOf<FunctionType>:$function_type,
    OptionalAttr<StrAttr>:$sym_visibility
  );
  let regions = (region
    MaxSizedRegion<1>:$requires,
    MaxSizedRegion<1>:$ensures,
    AnyRegion:$body
  );
  let hasVerifier = 1;
  let hasCustomAssemblyFormat = 1;

  let extraClassDeclaration = [{
    int64_t getMaxBindablePosition() {
      return getFunctionType().getNumInputs();
    }

    ::mlir::Type getBoundValueType(int64_t position) {
      return getFunctionType().getInputs()[position];
    }
  }];
}

def DepCallOp : Dep_Op<"call"> {
  let summary = "Call a function accepting dependent types";
  let arguments = (ins
    SymbolRefAttr:$callee,
    Variadic<AnyType>:$operands
  );
  let results = (outs Variadic<AnyType>:$results);
  let assemblyFormat =
      "$callee `(` $operands `)` attr-dict `:` functional-type($operands, $results)";
}

def DepPureCallOp : Dep_Op<"pure_call", [Pure]> {
  let summary = "Call a pure function accepting dependent types";
  let arguments = (ins
    SymbolRefAttr:$callee,
    Variadic<AnyType>:$operands
  );
  let results = (outs Variadic<AnyType>:$results);
  let hasVerifier = 1;
  let assemblyFormat =
      "$callee `(` $operands `)` attr-dict `:` functional-type($operands, $results)";
}

def DepGetParamOp : Dep_Op<"get_param", [Pure]> {
  let summary = "Extract an SSA value for a named type parameter";
  let arguments = (ins
    TypeAttrOf<DepBitVectorType>:$dep_type // TODO: extend to arbitrary dep. types
  );

  let results = (outs I64:$result);
  let assemblyFormat = "$dep_type attr-dict `:` type($result)";
}

def DepTypeConstructorOp : Dep_Op<"type.constructor", [
    SymbolName,
    SymbolVisibility,
    Symbol]> {
  let summary = "Constructor for types";
  let description = [{
    Creates an instance of a type with specified parameters allowing for
    non-trivial relations between parameters and pure computation during type
    elaboration.
  }];
  let arguments = (ins
    SymbolNameAttr:$sym_name,
    ArrayAttr:$binds, // TODO: same as other binds
    TypedArrayAttrBase<TypeAttr, "array of type attributes">:$input_types,
    OptionalAttr<StrAttr>:$sym_visibility
  );
  let regions = (region
    MaxSizedRegion<1>:$requires,
    SizedRegion<1>:$body
  );
  let hasVerifier = 1;
  let hasCustomAssemblyFormat = 1;

  let extraClassDeclaration = [{
    int64_t getMaxBindablePosition() {
      return getInputTypes().size();
    }

    ::mlir::Type getBoundValueType(int64_t position) {
      return ::mlir::cast<::mlir::TypeAttr>(getInputTypes()[position]).getValue();
    }
  }];
}

def DepTypeOp : Dep_Op<"type", [ConstantLike, Pure]> {
  let summary = "Materializes the type given as attribute as a value";
  let description = [{
    This is a constant-like operation creating a value of type `!dep.type`.
  }];
  let arguments = (ins
    TypeAttr:$arg_type
  );
  let results = (outs
    DepTypeType:$result
  );
  let hasVerifier = 1;
  let assemblyFormat = "$arg_type attr-dict";
}

def DepTypeSumOp : Dep_Op<"type.sum", [Pure]> {
  let summary = "Creates a sum type of the given types";
  let description = [{
    Type constructor creating a sum type, i.e., a type that can take any of the
    values of the types it is constructed from. In imperative languages, this
    can be understood as a tagged union.
  }];
  let arguments = (ins
    Variadic<DepTypeType>:$subtypes
  );
  let results = (outs
    DepTypeType:$result
  );
  let hasVerifier = 1;
  let assemblyFormat = "$subtypes attr-dict";
}

def DepTypeProductOp : Dep_Op<"type.product", [Pure]> {
  let summary = "Creates a product type of the given types";
  let description = [{
    Type constructor creating a product type, i.e., a type whose value is a
    combination (a cartesian product) of the values of its subtypes. In
    imperative languages, this can be seen as a tuple.

    The type may optionally have names for its elements, provided in an
    attribute co-indexed with the list of subtypes.
  }];
  let arguments = (ins
    Variadic<DepTypeType>:$subtypes,
    OptionalAttr<StrArrayAttr>:$names
  );
  let results = (outs
    DepTypeType:$result
  );
  let hasVerifier = 1;
  let hasCustomAssemblyFormat = 1;
}

def DepYieldOp: Dep_Op<"yield", [Terminator, Pure]> {
  let summary = "yield-like terminator for Dep dialect ops with regions";
  let arguments = (ins Variadic<AnyType>:$operands);
  let assemblyFormat = "($operands^)? attr-dict (`:` type($operands)^)?";
}

def DepCheckTypeParamsEqual : Dep_Op<"check_type_params_equal"> {
  let summary = "[testing] Check if two dependent types are equal in local context";
  let description = [{
    Require that two dependent types used in attributes can be proved to be equal
    in the context where the operation itself is placed. By definition, dependent
    types depend on values in the surrounding context so a global type performed by
    MLIR infrastructure may be insufficient.
  }];
  let arguments = (ins TypeAttrOf<DepBitVectorType>:$lhs,
                       TypeAttrOf<DepBitVectorType>:$rhs);
}

def DepUnify : Dep_Op<"unify", [Pure, DeclareOpInterfaceMethods<DepFactInterface>]> {
  let summary = "A Cast; makes a request to verify type equality to the typechecker";

  let arguments = (ins DepBitVectorType:$in);
  let results = (outs DepBitVectorType);
}

def DepBind : Dep_Op<"bind"> {
  let summary = "Tells the typechecker that a dependent parameter connects to a specific SSA value";
  let arguments = (ins TypeAttrOf<DepBitVectorType>:$lhs, I64:$ssa_value);
  let results = (outs);
}

def DepCallRequiresOp : Dep_Op<"call_requires"> {
  let summary = "Asserts a condition that must be true before entry into a dep.call";
  let arguments = (ins I1:$flag, StrAttr:$message);
  let results = (outs);
}

def DepCallEnsuresOp : Dep_Op<"call_ensures"> {
  let summary = "Asserts a condition that must be true after a dep.call has returned";
  let arguments = (ins I1:$flag, StrAttr:$message);
  let results = (outs);
}

def DepLocalRequiresOp : Dep_Op<"local_requires"> {
  let summary = "Asserts a condition within a function, directly from its requires region";
  let arguments = (ins I1:$flag, StrAttr:$message);
  let results = (outs);
}

def DepLocalEnsuresOp : Dep_Op<"local_ensures"> {
  let summary = "Asserts a condition within a function, from its ensures region";
  let arguments = (ins I1:$flag, StrAttr:$message);
  let results = (outs);
}
// bitvector ops --------------------------------------------------------------------

def BitvectorConcatOp : Dep_Op<"bitvector.concat", [DeclareOpInterfaceMethods<DepFactInterface>]> {
	let summary = "Concatenates two bitvectors.";

	let arguments = (ins
		DepBitVectorType:$v1,
		DepBitVectorType:$v2
	);

	let results = (outs DepBitVectorType);
}

def BitvectorZextOp : Dep_Op<"bitvector.zext", [DeclareOpInterfaceMethods<DepFactInterface>]> {
	let summary = "Lengthens the input bitvector by padding zeros next to the MSB.";
	let description = [{"Lengthens the input bitvector by padding zeros next to the MSB"}];

	let arguments = (ins
		DepBitVectorType:$value,
		SignlessIntegerOrIndexLike:$out_width
	);

	let results = (outs DepBitVectorType);
}

def BitvectorZerosOp : Dep_Op<"bitvector.zeros", [DeclareOpInterfaceMethods<DepFactInterface>]> {
	let summary = "Returns a fully reset bitvector of the given length";

	let arguments = (ins
		SignlessIntegerOrIndexLike:$out_width
	);

	let results = (outs DepBitVectorType);
}

def BitvectorOnesOp : Dep_Op<"bitvector.ones", [DeclareOpInterfaceMethods<DepFactInterface>]> {
	let summary = "Returns a fully set bitvector of the given length";

	let arguments = (ins
		SignlessIntegerOrIndexLike:$out_width
	);

	let results = (outs DepBitVectorType);
}

def BitvectorEmptyOp : Dep_Op<"bitvector.empty", [DeclareOpInterfaceMethods<DepFactInterface>]> {
	let summary = "Checks if a bitvector is empty";

	let arguments = (ins
		SignlessIntegerOrIndexLike:$out_width
	);

	let results = (outs I1);
}

def BitvectorFromIntOp : Dep_Op<"bitvector.from_int", [DeclareOpInterfaceMethods<DepFactInterface>]> {
	let summary = "Converts an integer to a bitvector, maintaining the width";

	let arguments = (ins
		SignlessIntegerOrIndexLike:$out_width
	);

	let results = (outs DepBitVectorType);
}

def BitvectorToIntOp : Dep_Op<"bitvector.to_int"> {
	let summary = "Converts a bitvector to a 64-bit integer";

	let arguments = (ins
    DepBitVectorType:$vec
	);

	let results = (outs I64);
}

def BitvectorShlOp : Dep_Op<"bitvector.shl"> {
	let summary = "Shifts a bitvector left and fills with zeros on the right";

	let arguments = (ins
		DepBitVectorType:$value,
		SignlessIntegerOrIndexLike:$out_width
	);

	let results = (outs DepBitVectorType);
}

def BitvectorShrOp : Dep_Op<"bitvector.shr"> {
	let summary = "Shifts a bitvector right and fills with zeros on the left";

	let arguments = (ins
		DepBitVectorType:$value,
		SignlessIntegerOrIndexLike:$out_width
	);

	let results = (outs DepBitVectorType);
}

def BitvectorOrOp : Dep_Op<"bitvector.or"> {
	let summary = "Bitwise OR between two bitvectors";

	let arguments = (ins
		DepBitVectorType:$x1,
		DepBitVectorType:$x2
	);

	let results = (outs DepBitVectorType);
}

def BitvectorAndOp : Dep_Op<"bitvector.and"> {
	let summary = "Bitwise AND between two bitvectors";

	let arguments = (ins
		DepBitVectorType:$x1,
		DepBitVectorType:$x2
	);

	let results = (outs DepBitVectorType);
}

def BitvectorEqualOp : Dep_Op<"bitvector.equal"> {
	let summary = "Equality check";

	let arguments = (ins
		DepBitVectorType:$x1,
		DepBitVectorType:$x2
	);

	let results = (outs I1);
}

def BitvectorRotateRightOp : Dep_Op<"bitvector.ror"> {
	let summary = "Bitvector right rotate";

	let arguments = (ins
		DepBitVectorType:$x1,
		SignlessIntegerOrIndexLike:$out_width
	);

	let results = (outs DepBitVectorType);
}

def BitvectorNonZeroOp : Dep_Op<"bitvector.nonzero"> {
	let summary = "Whether the contents of the bitvector is nonzero";

	let arguments = (ins
		DepBitVectorType:$x1
	);

	let results = (outs I1);
}

def BitvectorInvertOp : Dep_Op<"bitvector.invert"> {
	let summary = "Logical not";

	let arguments = (ins
		DepBitVectorType:$x1
	);

	let results = (outs DepBitVectorType);
}

#endif // DEP_OPS
