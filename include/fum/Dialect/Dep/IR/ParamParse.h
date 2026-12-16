//===- ParamParse.h - String parsing for dependent parameters------*- C++ -*-===//
//
// This file is licensed under the Apache License v2.0 with LLVM Exceptions.
// See https://llvm.org/LICENSE.txt for license information.
// SPDX-License-Identifier: Apache-2.0 WITH LLVM-exception
//
//===----------------------------------------------------------------------===//

#pragma once

#include "mlir/IR/Builders.h"
#include "mlir/IR/Location.h"
#include "mlir/IR/Value.h"
#include "llvm/ADT/StringRef.h"

namespace mlir::dep::param_parser
{
  LogicalResult expandParamToMLIR(llvm::StringRef param, Value& unifyWithOut, OpBuilder& builder, Location loc);
} // namespace mlir::dep::param_parser
