module
{
	// a bitvector is well-typed when its parameter is in-scope.
	// we need to be able to add bindings freely to a scope-state,
	// rather than simply having a "binds" clause.

	// a dep.func has a variadic parameter at the end, containing the parameters at the end in a
	// VariadicOfVariadic range
	dep.func @ConcatFunc(%v1 : !dep.bitvector<"N">, %v2 : !dep.bitvector<"M">, %N : i64, %M : i64)
		-> (!dep.bitvector<"M+N+1">, i64)
		binds {}
		// bind the parameters by their placement
	{
		// the concat operation introduces a new parameter into the scope, %width
		// with the implicit new constraint %width = %N + %N

		// we check that the arguments given for the lengths unify with those
		// already bound by the function op.
		%concat, %width = "dep.bitvector.concat"(%v1, %v2, %N, %M) :
			(!dep.bitvector<"N">, !dep.bitvector<"M">, i64, i64) -> (!dep.bitvector<"X">, i64)
		// now a new binding constraint exists:
		// %width = %N + %M

		// since these arith ops can't use our dependent type interface,
		// we would have to make typechecking a pass
		// OR: using dep.constant, dep.add to introduce constraints to the environment
		%1 = arith.constant 1 : i64
		%out_width = arith.addi %width, %1 : i64 // %out_width = %width + %1 is new constraint, also unifies with %N + %M + %1
		%out = "dep.bitvector.zext"(%concat, %out_width, %width) : (!dep.bitvector<"N+M+1">, i64)

		dep.yield %out : !dep.bitvector<"M+N+1">
	}

	dep.func @Main()
	{
		%5 = arith.constant 5 : i64
		%3 = arith.constant 3 : i64

		// create binding (%5) --> %v1 "N"
		%v1 = "dep.bitvector.zeros"(%5) : (i64) -> !dep.bitvector<"N">

		// create binding (%3) --> %v2 "M"
		%v2 = "dep.bitvector.ones"(%3) : (i64) -> !dep.bitvector<"M">

		// check the BVs are given the type they were defined with,
		// that their arguments unify with the ones in scope
		%v3 = dep.call @ConcatFunc(%v1, %v2, %5, %3) :
			(!dep.bitvector<"N">, !dep.bitvector<"M">) -> !dep.bitvector<"M+N+1">
		// idea: to pass constraints into the context outside of a function, make the
		// denotations "N" "M" and "N+M+1" first-class.
		// We can check that the signatures of the call and the function match (up to alpha-equivalence)

		// our system should make this thing into a constraint, as above
		// %8 = %5 + %3
		%8 = arith.addi %5, %3 : i64

		// this should type check, since %3 + %5 should unify with %8 in the checker
		%v4 = "dep.bitvector.ones"(%8) : (i64) -> !dep.bitvector<"M+N">
	}

	// dependent functions don't take type parameters
	// in requires and ensures region, reify the constraints (affine expressions?)
	// try simplifying to true...
	// if you can't, just emit RT code (perhaps with a warning!)
}
