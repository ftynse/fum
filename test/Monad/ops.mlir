// RUN: fum-opt %s | fum-opt | FileCheck %s
// RUN: fum-opt %s --mlir-print-op-generic | fum-opt | FileCheck %s

// Round-trip the maybe type with one, several, no, and nested value types.
// CHECK-LABEL: func.func private @maybe_types
// CHECK-SAME: !monad.maybe<i32>
// CHECK-SAME: !monad.maybe<i32, f32>
// CHECK-SAME: !monad.maybe<>
// CHECK-SAME: !monad.maybe<!monad.maybe<i32>>
func.func private @maybe_types(!monad.maybe<i32>, !monad.maybe<i32, f32>,
                               !monad.maybe<>, !monad.maybe<!monad.maybe<i32>>)

// Wrap several values, or none, as a success.
// CHECK-LABEL: func.func @wrap_values
// CHECK-SAME: (%[[A:.+]]: i32, %[[B:.+]]: f32)
// CHECK: monad.return %[[A]], %[[B]] : !monad.maybe<i32, f32>
// CHECK: monad.return : !monad.maybe<>
func.func @wrap_values(%a: i32, %b: f32)
    -> (!monad.maybe<i32, f32>, !monad.maybe<>) {
  %values = monad.return %a, %b : !monad.maybe<i32, f32>
  %nothing = monad.return : !monad.maybe<>
  return %values, %nothing : !monad.maybe<i32, f32>, !monad.maybe<>
}

// Create the maybe value that carries no value.
// CHECK-LABEL: func.func @maybe_none
// CHECK: monad.maybe.none : !monad.maybe<f32>
func.func @maybe_none() -> !monad.maybe<f32> {
  %result = monad.maybe.none : !monad.maybe<f32>
  return %result : !monad.maybe<f32>
}

// Bind the value carried by a maybe to a computatio_errn producing a maybe of
// another type.
// CHECK-LABEL: func.func @bind
// CHECK-SAME: (%[[INPUT:.+]]: !monad.maybe<i32>)
// CHECK: monad.do : !monad.maybe<f32> {
// CHECK: monad.bind %[[INPUT]], ^[[NEXT:.+]] : !monad.maybe<i32>
// CHECK: ^[[NEXT]](%{{.*}}: i32):
// CHECK: %[[WRAPPED:.+]] = monad.return %{{.*}} : !monad.maybe<f32>
// CHECK: monad.yield %[[WRAPPED]] : !monad.maybe<f32>
func.func @bind(%input: !monad.maybe<i32>) -> !monad.maybe<f32> {
  %result = monad.do : !monad.maybe<f32> {
    monad.bind %input, ^next : !monad.maybe<i32>
  ^next(%value: i32):
    %converted = arith.sitofp %value : i32 to f32
    %wrapped = monad.return %converted : !monad.maybe<f32>
    monad.yield %wrapped : !monad.maybe<f32>
  }
  return %result : !monad.maybe<f32>
}

// Bind a maybe carrying several values, and one carrying none.
// CHECK-LABEL: func.func @bind_values
// CHECK: monad.bind %{{.*}}, ^[[NEXT:.+]] : !monad.maybe<i32, i32>
// CHECK: ^[[NEXT]](%{{.*}}: i32, %{{.*}}: i32):
// CHECK: monad.bind %{{.*}}, ^[[GUARDED:.+]] : !monad.maybe<>
// CHECK: ^[[GUARDED]]:
func.func @bind_values(%pair: !monad.maybe<i32, i32>, %guard: !monad.maybe<>)
    -> !monad.maybe<i32> {
  %result = monad.do : !monad.maybe<i32> {
    monad.bind %pair, ^next : !monad.maybe<i32, i32>
  ^next(%a: i32, %b: i32):
    monad.bind %guard, ^guarded : !monad.maybe<>
  ^guarded:
    %sum = arith.addi %a, %b : i32
    %wrapped = monad.return %sum : !monad.maybe<i32>
    monad.yield %wrapped : !monad.maybe<i32>
  }
  return %result : !monad.maybe<i32>
}

// A single-block computatio_errn needs no predecessor for its entry block.
// CHECK-LABEL: func.func @do_single_block
// CHECK: monad.do : !monad.maybe<i32> {
// CHECK: monad.yield %{{.*}} : !monad.maybe<i32>
func.func @do_single_block(%input: !monad.maybe<i32>) -> !monad.maybe<i32> {
  %result = monad.do : !monad.maybe<i32> {
    monad.yield %input : !monad.maybe<i32>
  }
  return %result : !monad.maybe<i32>
}

// Build a left and a right, and branch on the side.
// CHECK-LABEL: func.func @either_branch
// CHECK: monad.either.left %{{.*}} : !monad.either<i32, f32>
// CHECK: monad.either.right %{{.*}} : !monad.either<i32, f32>
// CHECK: monad.either.branch %{{.*}}, left ^[[LEFT:.*]], right ^[[RIGHT:.*]] : !monad.either<i32, f32>
// CHECK: ^[[LEFT]](%{{.*}}: i32):
// CHECK: ^[[RIGHT]](%{{.*}}: f32):
func.func @either_branch(%x: i32, %y: f32, %flag: i1) -> f32 {
  %left = monad.either.left %x : !monad.either<i32, f32>
  %right = monad.either.right %y : !monad.either<i32, f32>
  %either = arith.select %flag, %left, %right : !monad.either<i32, f32>
  monad.either.branch %either, left ^left, right ^right : !monad.either<i32, f32>
^left(%l: i32):
  %converted = arith.sitofp %l : i32 to f32
  return %converted : f32
^right(%r: f32):
  return %r : f32
}

// Bind a right of another value type, with the left type of the do.
// CHECK-LABEL: func.func @either_bind
// CHECK: monad.do : !monad.either<i32, f32> {
// CHECK: monad.bind %{{.*}}, ^[[NEXT:.*]] : !monad.either<i32, i64>
// CHECK: ^[[NEXT]](%{{.*}}: i64):
func.func @either_bind(%input: !monad.either<i32, i64>) -> !monad.either<i32, f32> {
  %result = monad.do : !monad.either<i32, f32> {
    monad.bind %input, ^next : !monad.either<i32, i64>
  ^next(%value: i64):
    %converted = arith.sitofp %value : i64 to f32
    %success = monad.return %converted : !monad.either<i32, f32>
    monad.yield %success : !monad.either<i32, f32>
  }
  return %result : !monad.either<i32, f32>
}

// Bind a right carrying several values, and build one.
// CHECK-LABEL: func.func @either_multiple_right_types
// CHECK: monad.bind %{{.*}}, ^[[NEXT:.*]] : !monad.either<i32, i64, f32>
// CHECK: ^[[NEXT]](%[[A:.*]]: i64, %[[B:.*]]: f32):
// CHECK: monad.either.right %[[B]], %[[A]] : !monad.either<i32, f32, i64>
func.func @either_multiple_right_types(%input: !monad.either<i32, i64, f32>)
    -> !monad.either<i32, f32, i64> {
  %result = monad.do : !monad.either<i32, f32, i64> {
    monad.bind %input, ^next : !monad.either<i32, i64, f32>
  ^next(%a: i64, %b: f32):
    %swapped = monad.either.right %b, %a : !monad.either<i32, f32, i64>
    monad.yield %swapped : !monad.either<i32, f32, i64>
  }
  return %result : !monad.either<i32, f32, i64>
}

// Handle the cases of an error with dep.sum.switch inside a monad.do.
// CHECK-LABEL: func.func @do_sum_switch
// CHECK: monad.either.branch %{{.*}}, left ^[[ERROR:.*]], right ^[[VALUE:.*]] :
// CHECK: ^[[ERROR]](%[[E:.*]]: !dep.sum<io_err(i32), parse_err>):
// CHECK: dep.sum.switch %[[E]] : !dep.sum<io_err(i32), parse_err>, [
// CHECK-NEXT: io_err: ^[[io_err:.*]],
// CHECK-NEXT: parse_err: ^[[parse_err:.*]]
// CHECK-NEXT: ]
// CHECK: ^[[io_err]](%{{.*}}: i32):
// CHECK: ^[[parse_err]]:
// CHECK: ^[[VALUE]](%{{.*}}: f32):
func.func @do_sum_switch(%input: !monad.either<!dep.sum<io_err(i32), parse_err>, f32>)
    -> !monad.either<i32, f32> {
  %result = monad.do : !monad.either<i32, f32> {
    monad.either.branch %input, left ^error, right ^value
        : !monad.either<!dep.sum<io_err(i32), parse_err>, f32>
  ^error(%e: !dep.sum<io_err(i32), parse_err>):
    dep.sum.switch %e : !dep.sum<io_err(i32), parse_err>, [
      io_err: ^io_err,
      parse_err: ^parse_err
    ]
  ^io_err(%code: i32):
    %io_err_error = monad.either.left %code : !monad.either<i32, f32>
    monad.yield %io_err_error : !monad.either<i32, f32>
  ^parse_err:
    %zero = arith.constant 0 : i32
    %parse_err_error = monad.either.left %zero : !monad.either<i32, f32>
    monad.yield %parse_err_error : !monad.either<i32, f32>
  ^value(%v: f32):
    %success = monad.return %v : !monad.either<i32, f32>
    monad.yield %success : !monad.either<i32, f32>
  }
  return %result : !monad.either<i32, f32>
}
