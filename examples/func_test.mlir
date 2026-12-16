module
{
  dep.func @f(%value : !dep.bitvector<"M">)
    -> !dep.bitvector<"K">
  requires {
  ^bb0(%arg0 : !dep.bitvector<"M">):
    %5 = arith.constant 5 : i64
    %M = dep.get_param !dep.bitvector<"M"> : i64
    %assert = arith.cmpi ugt, %M, %5 : i64
    dep.yield %assert : i1
  }
  ensures {
  ^bb0(%in : !dep.bitvector<"M">, %out: !dep.bitvector<"K">):
    %M = dep.get_param !dep.bitvector<"M"> : i64
    %K = dep.get_param !dep.bitvector<"K"> : i64
    %assert = arith.cmpi ugt, %M, %K : i64
    dep.yield %assert : i1
  }
  {
    %10 = arith.constant 10 : i64
    %ret = "dep.bitvector.zeros"(%10) : (i64) -> (!dep.bitvector<"K">)
    dep.yield %ret : !dep.bitvector<"K">
  }

  func.func @g() -> ()
  {
    %10 = arith.constant 10 : i64
    %y = "dep.bitvector.zeros"(%10) : (i64) -> (!dep.bitvector<"K">)
    %x = dep.call @f(%y) : (!dep.bitvector<"K">) -> !dep.bitvector<"Y">
    dep.yield
  }
}
