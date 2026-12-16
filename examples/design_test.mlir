module
{
	dep.func @ConcatFunc(%v1 : !dep.bitvector<"N">, %v2 : !dep.bitvector<"M">)
		-> (!dep.bitvector<"M+N">)
  ensures
  {
  ^bb0(%v1 : !dep.bitvector<"N">, %v2 : !dep.bitvector<"M">, %out : !dep.bitvector<"M+N">):
    %p1 = dep.get_param !dep.bitvector<"N"> : i64
    %p2 = dep.get_param !dep.bitvector<"M"> : i64
    %out_p = dep.get_param !dep.bitvector<"M+N"> : i64
    %sum = arith.addi %p1, %p2 : i64
    %assert = arith.cmpi eq, %sum, %out_p : i64
    dep.yield %assert : i1
  }
	{
		%concat = "dep.bitvector.concat"(%v1, %v2) :
			(!dep.bitvector<"N">, !dep.bitvector<"M">) -> (!dep.bitvector<"X">)

		%concat_out = "dep.unify"(%concat) : (!dep.bitvector<"X">) -> !dep.bitvector<"M+N">
		dep.yield %concat_out : !dep.bitvector<"M+N"> // introduces proof obligation that M+N === X
	}

  dep.func @DepFunc(%v1 : !dep.bitvector<"X1">, %v2 : !dep.bitvector<"X2">, %v3 : !dep.bitvector<"X3">)
    -> ()
  requires
  {
  ^bb0(%v1 : !dep.bitvector<"X1">, %v2 : !dep.bitvector<"X2">, %v3 : !dep.bitvector<"X3">):
    %p1 = dep.get_param !dep.bitvector<"X1"> : i64
    %p2 = dep.get_param !dep.bitvector<"X2"> : i64
    %p3 = dep.get_param !dep.bitvector<"X3"> : i64
    %diff = arith.subi %p3, %p1 : i64
    %assert = arith.cmpi eq, %diff, %p2 : i64
    dep.yield %assert : i1
  }
  {
    dep.yield
  }

  dep.func @Main() -> ()
  {
    %c5 = arith.constant 5 : i64
    %x1 = "dep.bitvector.zeros"(%c5) : (i64) -> !dep.bitvector<"X1">
    %c3 = arith.constant 3 : i64
    %x2 = "dep.bitvector.zeros"(%c3) : (i64) -> !dep.bitvector<"X2">
    // if the above parameter is X1 too, we need to ensure typechecking fails!!

    %x3 = dep.call @ConcatFunc(%x1, %x2) : (!dep.bitvector<"X1">, !dep.bitvector<"X2">) -> !dep.bitvector<"X3">

    dep.call @DepFunc(%x1, %x2, %x3) : (!dep.bitvector<"X1">, !dep.bitvector<"X2">, !dep.bitvector<"X3">) -> ()

    dep.yield
  }
}
