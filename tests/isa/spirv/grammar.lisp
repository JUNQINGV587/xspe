;; the generated grammar tables: opcodes, enumerants, operands, aliases

(in-package :lps3.spirv)

(setq *print-pretty* nil) ; ECL pretty-prints long ~S output, ctil never does
(format t "IAdd ~A IAddCarry ~A Shuffle ~A ExtInst ~A~%" (spv-opcode OpIAdd) (spv-opcode OpIAddCarry)
        (spv-opcode OpVectorShuffle) (spv-opcode OpExtInst))
(format t "FindUMsb ~A Fma ~A~%" (spv-opcode FindUMsb "GLSL.std.450") (spv-opcode "Fma" "GLSL.std.450"))
(format t "StorageBuffer ~A GLCompute ~A Dim1D ~A~%" (spv-enum StorageClass StorageBuffer)
        (spv-enum ExecutionModel GLCompute) (spv-enum Dim "1D"))
(format t "Bias|Lod ~A ArrayStride ~A Block ~A GlobalInvocationId ~A~%" (spv-enum ImageOperands Bias Lod)
        (spv-enum Decoration ArrayStride) (spv-enum Decoration Block) (spv-enum BuiltIn GlobalInvocationId))
(format t "alias ~A ~A~%" (spv-opcode OpDecorateStringGOOGLE) (spv-enum ImageOperands MakeTexelAvailableKHR))
(let ((i (spv-find-inst 'OpEntryPoint)))
  (format t "~A ~A ~A ~S~%" (spvi-name i) (spvi-opcode i) (spvi-class i) (spvi-operands i)))
(format t "params ~S~%" (spve-params (spv-find-enum "Decoration" "ArrayStride")))
(format t "grammar ~S~%" *spv-grammar*)
(format t "core instructions ~A~%" (length *spv-inst-list*))
