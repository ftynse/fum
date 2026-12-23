set(LLVM_TARGET_DEFINITIONS MonadTypeInterfaces.td)
mlir_tablegen(MonadTypeInterfaces.h.inc -gen-type-interface-decls)
mlir_tablegen(MonadTypeInterfaces.cpp.inc -gen-type-interface-defs)
add_mlir_dialect_tablegen_target(MLIRMonadTypeInterfacesIncGen)
add_mlir_doc(MonadTypeInterfaces MonadTypeInterfaces Monad/ -gen-type-interface-docs)

add_mlir_interface(MonadOpInterfaces)
add_mlir_doc(MonadOpInterfaces MonadOpInterfaces Monad/ -gen-op-interface-docs)
