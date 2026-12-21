module {
	dep.func @ZeroExtend(%out_width : i64, %value : !dep.bitvector<"N">)
		->!dep.bitvector<"out_width">
  requires {
  ^bb0(%out_width : i64, %value : !dep.bitvector<"N">):
    %N = dep.get_param !dep.bitvector<"N"> : i64
		%assert = arith.cmpi uge, %out_width, %N : i64
		dep.yield %assert : i1
	}
  ensures {
  ^bb0(%out_width : i64, %value : !dep.bitvector<"N">, %out : !dep.bitvector<"out_width">):
    %out_param = dep.get_param !dep.bitvector<"out_width"> : i64
    %assert = arith.cmpi eq, %out_width, %out_param : i64
		dep.yield %assert : i1
	}
	{
		%ret = "dep.bitvector.zext"(%value, %out_width) :
			(!dep.bitvector<"N">, i64) -> (!dep.bitvector<"out_width">)
		dep.yield %ret : !dep.bitvector<"out_width">
	}

  dep.func @DividesPure(%numerator : i64, %denominator : i64) -> i1
  {
    %c0 = arith.constant 0 : i64
    %zero = arith.cmpi eq, %denominator, %c0 : i64
    cf.cond_br %zero, ^bb0, ^bb1(%numerator, %denominator : i64, i64)

    ^bb0:
      %false = arith.constant 0 : i1
      dep.yield %false : i1

    ^bb1(%n : i64, %d : i64):
      %last = scf.while (%arg0 = %n) : (i64) -> i64
      {
        %cond = arith.cmpi ugt, %arg0, %c0 : i64
        scf.condition(%cond) %n : i64
      } do {
      ^bb0(%arg0 : i64):
        %next = arith.subi %arg0, %d : i64
        scf.yield %next : i64
      }

      %ret = arith.cmpi eq, %c0, %last : i64
      dep.yield %ret : i1
  }

	dep.func @Replicate(%out_width : i64, %value : !dep.bitvector<"N">)
		-> !dep.bitvector<"out_width">
		requires {
		^bb0(%out_width : i64, %value : !dep.bitvector<"N">):
			// we must check that N divides out_width
      %N = dep.get_param !dep.bitvector<"N"> : i64
			%assert = dep.pure_call @DividesPure(%out_width, %N) : (i64, i64) -> i1

			dep.yield %assert : i1
		}
    ensures {
    ^bb0(%out_width : i64, %value : !dep.bitvector<"N">, %out : !dep.bitvector<"out_width">):
      %out_param = dep.get_param !dep.bitvector<"out_width"> : i64
      %assert = arith.cmpi eq, %out_param, %out_width : i64

      dep.yield %assert : i1
    }
	{
		%zero_vec = "dep.bitvector.zeros"(%out_width) : (i64) -> (!dep.bitvector<"out_width">)

		%c_zero = arith.constant 0 : index
		%c_one = arith.constant 1 : index
    %N = dep.get_param !dep.bitvector<"N"> : i64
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

  dep.func @RotateRight(%data : !dep.bitvector<"M">, %amount : i64)
		-> !dep.bitvector<"M">
	{
		%result = "dep.bitvector.ror"(%data, %amount) : (!dep.bitvector<"M">, i64) -> (!dep.bitvector<"M">)
		dep.yield %result : !dep.bitvector<"M">
	}

	dep.func @HighestSetBitNotZero(%x : !dep.bitvector<"X">) -> i64
	{
		%zero64 = arith.constant 0 : i64
		%vec, %highest_bit =
		scf.while (%arg0 = %x, %arg1 = %zero64) : (!dep.bitvector<"X">, i64) -> (!dep.bitvector<"X">, i64) 
		{
			%condition = "dep.bitvector.nonzero"(%arg0) : (!dep.bitvector<"X">) -> i1
			scf.condition(%condition) %arg0, %arg1 : !dep.bitvector<"X">, i64
		} do {
		^bb0(%arg2 : !dep.bitvector<"X">, %arg3 : i64):
			%one = arith.constant 1 : i64
			%one64 = arith.constant 1 : i64
			%next = "dep.bitvector.shr"(%arg2, %one) : (!dep.bitvector<"X">, i64) -> !dep.bitvector<"X">
			%next2 = arith.addi %arg3, %one : i64
			scf.yield %next, %next2 : !dep.bitvector<"X">, i64
		}

		dep.yield %highest_bit : i64
	}

  dep.func @DecodeBitMasks(%M : i64, %immN : i1, %imms : !dep.bitvector<"6">, %immr : !dep.bitvector<"6">, %immediate : i1)
		-> (!dep.bitvector<"M">, !dep.bitvector<"M">)
  requires
  {
  ^bb0(%M : i64, %immN : i1, %imms : !dep.bitvector<"6">, %immr : !dep.bitvector<"6">, %immediate : i1):
    %param = dep.get_param !dep.bitvector<"6"> : i64
    %c6 = arith.constant 6 : i64
    %assert = arith.cmpi eq, %param, %c6 : i64
    dep.yield %assert : i1
  }
	{
		// var levels : bits(6);

		// // Compute log2 of element size
		// // 2^len must be in range [2, M]
		// if immN::NOT(imms) == '000000x' then Undefined(); end;
    %immN_vec = "dep.bitvector.from_int"(%immN) : (i1) -> !dep.bitvector<"1">
    %not_imms = "dep.bitvector.invert"(%imms) : (!dep.bitvector<"6">) -> !dep.bitvector<"6">
    %check_vec = "dep.bitvector.concat"(%immN_vec, %not_imms) : (!dep.bitvector<"1">, !dep.bitvector<"6">) -> !dep.bitvector<"7">

		// let len : integer{} = HighestSetBitNZ(immN::NOT(imms));
		%len = dep.call @HighestSetBitNotZero(%check_vec) : (!dep.bitvector<"7">) -> i64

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
    %ones_len = "dep.bitvector.ones"(%len) : (i64) -> !dep.bitvector<"len">
    %c6 = arith.constant 6 : i64
		%levels = "dep.bitvector.zext"(%ones_len, %c6) : (!dep.bitvector<"len">, i64) -> !dep.bitvector<"6">

		// // For logical immediates an all-ones value of s is reserved
		// // since it would generate a useless all-ones result (many times)
		// if immediate && (imms AND levels) == levels then Undefined(); end;
		%imms_and_levels = "dep.bitvector.and"(%imms, %levels) : (!dep.bitvector<"6">, !dep.bitvector<"6">) -> !dep.bitvector<"6">
		%cnd2_rhs = "dep.bitvector.equal"(%imms_and_levels, %levels) : (!dep.bitvector<"6">, !dep.bitvector<"6">) -> i1
		%cnd2 = arith.andi %immediate, %cnd2_rhs : i1
		%c_one1 = arith.constant 1 : i1
		%cnd2_inv = arith.xori %cnd2, %c_one1 : i1
		cf.assert %cnd2, "if immediate && (imms AND levels) == levels then Undefined()"

		// let s : integer{} = UInt(imms AND levels);
		%s = "dep.bitvector.to_int"(%imms_and_levels) : (!dep.bitvector<"6">) -> i64

		// let r : integer{} = UInt(immr AND levels);
		%immr_and_levels = "dep.bitvector.and"(%immr, %levels) : (!dep.bitvector<"6">, !dep.bitvector<"6">) -> !dep.bitvector<"6">
		%r = "dep.bitvector.to_int"(%immr_and_levels) : (!dep.bitvector<"6">) -> i64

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
		%rotated_welem = dep.call @RotateRight(%welem, %r) :
			(!dep.bitvector<"esize">, i64) -> !dep.bitvector<"esize">
		%wmask = dep.call @Replicate(%esize, %rotated_welem) :
			(i64, !dep.bitvector<"esize">) -> !dep.bitvector<"M">

		// let tmask : bits(M) = Replicate{}(telem);
		%tmask = dep.call @Replicate(%M, %telem) : (i64, !dep.bitvector<"esize">) -> !dep.bitvector<"M">

		// return (wmask, tmask);
		dep.yield %wmask, %tmask : !dep.bitvector<"M">, !dep.bitvector<"M">
	}

}
