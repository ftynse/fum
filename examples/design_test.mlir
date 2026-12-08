module
{
	dep.func @ConcatFunc(%v1 : !dep.bitvector<"N">, %v2 : !dep.bitvector<"M">)
		-> (!dep.bitvector<"M+N">)
	{
		%concat = "dep.bitvector.concat"(%v1, %v2) :
			(!dep.bitvector<"N">, !dep.bitvector<"M">) -> (!dep.bitvector<"X">)

		%concat_out = "dep.unify"(%concat) : (!dep.bitvector<"X">) -> !dep.bitvector<"M+N">
		dep.yield %concat_out : !dep.bitvector<"M+N"> // introduces proof obligation that M+N === X
	}
}
