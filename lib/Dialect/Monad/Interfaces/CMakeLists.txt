add_mlir_dialect_library(MLIRMonadInterfaces
  MonadOpInterfaces.cpp
  MonadTypeInterfaces.cpp

  ADDITIONAL_HEADER_DIRS
  ${PROJECT_SOURCE_DIR}/include/

  DEPENDS
  MLIRMonadOpInterfacesIncGen
  MLIRMonadTypeInterfacesIncGen

  LINK_LIBS PUBLIC
  MLIRIR
  )
