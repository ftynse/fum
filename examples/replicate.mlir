module {
  // expects 
  dep.func @Replicate(%out_width : i64, %value : !dep.bitvector<"N">)
    -> !dep.bitvector<"out_width">
	{
		%zero_vec = "dep.bitvector.zeros"(%out_width) : (i64) -> (!dep.bitvector<"out_width">)

		%c_zero = arith.constant 0 : index
		%c_one = arith.constant 1 : index
		%q64 = arith.divsi %out_width, %N : i64
		%q = arith.index_cast %q64 : i64 to index
		%out_vector = scf.for %i = %c_zero to %q step %c_one iter_args(%arg0 = %zero_vec) -> (!dep.bitvector<"out_width">)
		{
			%arg0_shifted = "dep.bitvector.shl"(%arg0, %N) :
				(!dep.bitvector<"out_width">, i64) -> (!dep.bitvector<"out_width">)
			%next = "dep.bitvector.or"(%arg0, %arg0_shifted) :
				(!dep.bitvector<"out_width">, !dep.bitvector<"out_width">) -> (!dep.bitvector<"out_width">)

			scf.yield %next : !dep.bitvector<"out_width">
		}

		dep.yield %out_vector : !dep.bitvector<"out_width">
	}
}
