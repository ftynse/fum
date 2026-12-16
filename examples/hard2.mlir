module
{
	dep.func @ConcatFunc(%v1 : !dep.bitvector<"N">, %v2 : !dep.bitvector<"M">, %N : i64, %M : i64)
		-> (!dep.bitvector<"M+N+1">, i64)
		binds {}
	{
		%concat, %width = "dep.bitvector.concat"(%v1, %v2, %N, %M) :
			(!dep.bitvector<"N">, !dep.bitvector<"M">, i64, i64) -> (!dep.bitvector<"X">, i64)

		%1 = arith.constant 1 : i64
		%out_width = arith.addi %width, %1 : i64 // %out_width = %width + %1 is new constraint, also unifies with %N + %M + %1
		%out = "dep.bitvector.zext"(%concat, %out_width, %width) : (!dep.bitvector<"N+M+1">, i64)

		dep.yield %out : !dep.bitvector<"M+N+1">
	}

	dep.func @Main() ...
	{
		%5 = arith.constant 5 : i64
		%3 = arith.constant 3 : i64
		%v1 = "dep.bitvector.zeros"(%5) : (i64) -> !dep.bitvector<"N">
		%v2 = "dep.bitvector.ones"(%3) : (i64) -> !dep.bitvector<"M">

		%v3 = dep.call @ConcatFunc(%v1, %v2, %5, %3) :
			(!dep.bitvector<"N">, !dep.bitvector<"M">) -> !dep.bitvector<"M+N+1">

		%8 = arith.addi %5, %3 : i64

		%v4 = "dep.bitvector.ones"(%8) : (i64) -> !dep.bitvector<"M+N">
	}
}
