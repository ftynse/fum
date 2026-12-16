module
{
  func.func @hmm(%X: i64, %Y: i64) -> i1
  {
    %eq = arith.cmpi eq, %X, %Y : i64
    %x = arith.constant 1 : i1
    cf.assert %x, "ahh!"
    %z = arith.subi %x, %eq : i1
    func.return %z : i1
  }
}
