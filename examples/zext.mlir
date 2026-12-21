module {
	dep.func @ZeroExtend(%out_width : i64, %value : !dep.bitvector<"N">)
		->!dep.bitvector<"out_width">
  requires {
  ^bb0(%out_width : i64, %value : !dep.bitvector<"N">):
    %N = dep.get_param %value : i64
		%assert = arith.cmpi uge, %out_width, %N : i64
		dep.yield %assert : i1
	}
  ensures {
  ^bb0(%out_width : i64, %value : !dep.bitvector<"N">, %out : !dep.bitvector<"out_width">):
    %N = dep.get_param %value : i64
    %out = dep.get_param %out : i64
    %assert = arith.cmpi eq, %N, %out : i64
		dep.yield %assert : i1
	}
	{
		%ret = "dep.bitvector.zext"(%value, %out_width) :
			(!dep.bitvector<"N">, i64) -> (!dep.bitvector<"out_width">)
		dep.yield %ret : !dep.bitvector<"out_width">
	}

	dep.func @Replicate(%out_width : i64, %value : !dep.bitvector<"N">, %N : i64)
		-> !dep.bitvector<"out_width">
		binds {
			%out_width -> "out_width",
			%N -> "N"
		}
		requires {
		^bb0(%arg0 : i64, %arg1 : i64):
			// we must check that N divides out_width
			//%q = arith.divsi %arg0, %arg1 : i64
			//%product = arith.muli %q, %arg1 : i64
			//%diff = arith.subi %arg1, %product : i64
			//%zero = arith.constant 0 : i64
			//%assert = arith.cmpi ne, %diff, %zero : i64
			%assert = arith.constant 1 : i1

			dep.yield %assert : i1
		}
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

	dep.func @RotateRight(%M : i64, %data : !dep.bitvector<"M">, %amount : i64)
		-> !dep.bitvector<"M">
		binds {
			%M -> "M"
		}
	{
		%result = "dep.bitvector.ror"(%data, %amount) : (!dep.bitvector<"M">, i64) -> (!dep.bitvector<"M">)
		dep.yield %result : !dep.bitvector<"M">
	}

	func.func @HighestSetBitNotZero(%x : i7) -> i64
	{
		%zero64 = arith.constant 0 : i64
		%highest_bit =
		scf.while (%arg0 = %x, %arg1 = %zero64) : (i7, i64) -> i64 
		{
			%zero7 = arith.constant 0 : i7
			%condition = arith.cmpi ne, %arg0, %zero7 : i7
			scf.condition(%condition) %arg0 : i7
		} do {
		^bb0(%arg2 : i7, %arg3 : i64):
			%one7 = arith.constant 1 : i7
			%one64 = arith.constant 1 : i64
			%next = arith.shrui %arg2, %one7 : i7
			%next2 = arith.addi %arg3, %one64 : i64
			scf.yield %next, %next2 : i7, i64
		}

		func.return %highest_bit : i64
	}

	dep.func @DecodeBitMasks(%M : i64, %immN : i1, %imms : i6, %immr : i6, %immediate : i1)
		-> (!dep.bitvector<"M">, !dep.bitvector<"M">)
		binds {
			%M -> "M"
		}
	{
		// var levels : bits(6);

		// // Compute log2 of element size
		// // 2^len must be in range [2, M]
		// if immN::NOT(imms) == '000000x' then Undefined(); end;
		%neg_mask = arith.constant 0x3f : i6
		%imms_neg = arith.xori %imms, %neg_mask : i6
		%imms_neg7 = arith.extui %imms_neg : i6 to i7
		%immN_ext = arith.extui %immN : i1 to i7
		%c_six = arith.constant 6 : i7
		%immN_shifted = arith.shli %immN_ext, %c_six : i7
		%immN_concat_not_imms = arith.ori %imms_neg7, %immN_shifted : i7

		%c_one7 = arith.constant 1 : i7
		%condition = arith.cmpi ugt, %immN_concat_not_imms, %c_one7 : i7
		cf.assert %condition, "if immN::NOT(imms) == '000000x' then Undefined()"

		// let len : integer{} = HighestSetBitNZ(immN::NOT(imms));
		%len = func.call @HighestSetBitNotZero(%immN_concat_not_imms) : (i7) -> i64

		// assert 2 <= (2^len) && (2^len) <= M;
		%one_const = arith.constant 1 : i64
		%len_exp = arith.shli %one_const, %len : i64
		%two_const = arith.constant 2 : i64
		%cnd1_lhs = arith.cmpi ule, %two_const, %len_exp : i64
		%cnd1_rhs = arith.cmpi ule, %len_exp, %M : i64
		%cnd1 = arith.andi %cnd1_lhs, %cnd1_rhs : i1
		cf.assert %cnd1, "assert 2 <= (2^len) && (2^len) <= M"

		// // Determine s, r and s - r parameters

		// levels = ZeroExtend{6}(Ones{len});
		%levels = arith.subi %len_exp, %one_const : i64
		%levels6 = arith.trunci %levels : i64 to i6

		// // For logical immediates an all-ones value of s is reserved
		// // since it would generate a useless all-ones result (many times)
		// if immediate && (imms AND levels) == levels then Undefined(); end;
		%imms_and_levels = arith.andi %imms, %levels6 : i6
		%cnd2_rhs = arith.cmpi eq, %imms_and_levels, %levels6 : i6
		%cnd2 = arith.andi %immediate, %cnd2_rhs : i1
		%c_one1 = arith.constant 1 : i1
		%cnd2_inv = arith.xori %cnd2, %c_one1 : i1
		cf.assert %cnd2, "if immediate && (imms AND levels) == levels then Undefined()"

		// let s : integer{} = UInt(imms AND levels);
		%s = arith.extui %imms_and_levels : i6 to i64

		// let r : integer{} = UInt(immr AND levels);
		%immr_and_levels = arith.andi %immr, %levels6 : i6
		%r = arith.extui %immr_and_levels : i6 to i64

		// let diff : integer{} = s - r;    // 6-bit subtract with borrow
		%diff = arith.subi %s, %r : i64

		// let esize : integer{} = 1 << len;
		%one_const64 = arith.constant 1 : i64
		%esize = arith.shli %one_const64, %len : i64

		// let d : integer{}     = UInt(diff[len-1:0]);
		%const_64 = arith.constant 64 : i64
		%shift_amount = arith.subi %const_64, %len : i64
		%shifted_d = arith.shli %diff, %shift_amount : i64
		%d = arith.shrui %shifted_d, %shift_amount : i64

		// let welem : bits(esize) = ZeroExtend{}(Ones{s + 1});
		%c_one = arith.constant 1 : i64
		%s_plus_one = arith.addi %s, %c_one : i64
		%s_ones_vec = "dep.bitvector.ones"(%s_plus_one) : (i64) -> !dep.bitvector<"s_plus_one">
		%welem = "dep.bitvector.zext"(%s_ones_vec, %esize) : (!dep.bitvector<"s_plus_one">, i64) -> !dep.bitvector<"esize">

		// let telem : bits(esize) = ZeroExtend{}(Ones{d + 1});
		%d_plus_one = arith.addi %s, %c_one : i64
		%d_ones_vec = "dep.bitvector.ones"(%d_plus_one) : (i64) -> !dep.bitvector<"d_plus_one">
		%telem = "dep.bitvector.zext"(%d_ones_vec, %esize) : (!dep.bitvector<"d_plus_one">, i64) -> !dep.bitvector<"esize">

		// let wmask : bits(M) = Replicate{}(ROR(welem, r));
		%rotated_welem = dep.call @RotateRight(%M, %welem, %r) :
			(i64, !dep.bitvector<"esize">, i64) -> !dep.bitvector<"esize">
		%wmask = dep.call @Replicate(%M, %rotated_welem, %esize) :
			(i64, !dep.bitvector<"esize">, i64) -> !dep.bitvector<"M">

		// let tmask : bits(M) = Replicate{}(telem);
		%tmask = dep.call @Replicate(%M, %telem) : (i64, !dep.bitvector<"esize">) -> !dep.bitvector<"M">

		// return (wmask, tmask);
		dep.yield %wmask, %tmask : !dep.bitvector<"M">, !dep.bitvector<"M">
	}
}
