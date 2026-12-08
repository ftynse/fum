module {
  dep.func @ConcatFunc(%arg0: !dep.bitvector<"N">, %arg1: !dep.bitvector<"M">) -> !dep.bitvector<"M+N">
  {
    %0 = dep.get_param !dep.bitvector<"N"> : i64
    %1 = dep.get_param !dep.bitvector<"M"> : i64
    %2 = arith.addi %0, %1 : i64
    %3 = "dep.bitvector.concat"(%arg0, %arg1) : (!dep.bitvector<"N">, !dep.bitvector<"M">) -> !dep.bitvector<"X">
    %4 = dep.get_param !dep.bitvector<"N"> : i64
    %5 = dep.get_param !dep.bitvector<"M"> : i64
    %6 = arith.addi %5, %4 : i64
    %7 = arith.cmpi eq, %2, %6 : i64
    cf.assert %7, "failed to unify dependent type parameters!"
    %8 = "dep.unify"(%3) : (!dep.bitvector<"X">) -> !dep.bitvector<"M+N">
    dep.yield %8 : !dep.bitvector<"M+N">
  }
}
