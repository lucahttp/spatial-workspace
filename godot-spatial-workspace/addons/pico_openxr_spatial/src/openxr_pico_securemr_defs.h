#pragma once

#include <openxr/openxr.h>
#include <stdint.h>

#if !defined(XR_DEFINE_OPAQUE_64)
#if defined(__LP64__) || defined(_WIN64) || (defined(__x86_64__) && !defined(__ILP32__)) || defined(_M_X64) || defined(__ia64) || defined(_M_IA64) || defined(__aarch64__) || defined(__powerpc64__) || (defined(__riscv) && __riscv_xlen == 64)
#define XR_DEFINE_OPAQUE_64(object) typedef struct object##_T *object;
#else
#define XR_DEFINE_OPAQUE_64(object) typedef uint64_t object;
#endif
#endif

#ifndef XR_PICO_secure_mixed_reality
#define XR_PICO_secure_mixed_reality 1
#define XR_PICO_secure_mixed_reality_SPEC_VERSION 2
#define XR_PICO_SECURE_MIXED_REALITY_EXTENSION_NAME "XR_PICO_secure_mixed_reality"

#define XR_PIPELINE_RUN_IDLE_PICO 0
#define XR_MAX_OPERATOR_NODE_NAME_PICO 512
#define XR_MAX_ARITHMETIC_COMPOSE_OPERATOR_CONFIG_LENGTH_PICO 2048

XR_DEFINE_OPAQUE_64(XrSecureMrPipelineRunPICO)
XR_DEFINE_OPAQUE_64(XrSecureMrPipelineTensorPICO)
XR_DEFINE_OPAQUE_64(XrSecureMrOperatorPICO)
XR_DEFINE_HANDLE(XrSecureMrTensorPICO)
XR_DEFINE_HANDLE(XrSecureMrFrameworkPICO)
XR_DEFINE_HANDLE(XrSecureMrPipelinePICO)

#define XR_TYPE_SECURE_MR_FRAMEWORK_CREATE_INFO_PICO ((XrStructureType)1010007000)
#define XR_TYPE_SECURE_MR_PIPELINE_CREATE_INFO_PICO ((XrStructureType)1010007001)
#define XR_TYPE_SECURE_MR_OPERATOR_BASE_HEADER_PICO ((XrStructureType)1010007002)
#define XR_TYPE_SECURE_MR_OPERATOR_CREATE_INFO_PICO ((XrStructureType)1010007003)
#define XR_TYPE_SECURE_MR_OPERATOR_MODEL_PICO ((XrStructureType)1010007004)
#define XR_TYPE_SECURE_MR_OPERATOR_UPDATE_GLTF_PICO ((XrStructureType)1010007005)
#define XR_TYPE_SECURE_MR_OPERATOR_RENDER_TEXT_PICO ((XrStructureType)1010007006)
#define XR_TYPE_SECURE_MR_OPERATOR_ARITHMETIC_COMPOSE_PICO ((XrStructureType)1010007007)
#define XR_TYPE_SECURE_MR_OPERATOR_COMPARISON_PICO ((XrStructureType)1010007008)
#define XR_TYPE_SECURE_MR_OPERATOR_NORMALIZE_PICO ((XrStructureType)1010007009)
#define XR_TYPE_SECURE_MR_OPERATOR_NON_MAXIMUM_SUPPRESSION_PICO ((XrStructureType)1010007010)
#define XR_TYPE_SECURE_MR_TENSOR_BUFFER_PICO ((XrStructureType)1010007011)
#define XR_TYPE_SECURE_MR_TENSOR_CREATE_INFO_BASE_HEADER_PICO ((XrStructureType)1010007012)
#define XR_TYPE_SECURE_MR_TENSOR_CREATE_INFO_SHAPE_PICO ((XrStructureType)1010007013)
#define XR_TYPE_SECURE_MR_TENSOR_CREATE_INFO_GLTF_PICO ((XrStructureType)1010007014)
#define XR_TYPE_SECURE_MR_OPERATOR_UV_TO_3D_PICO ((XrStructureType)1010007015)
#define XR_TYPE_SECURE_MR_PIPELINE_EXECUTE_PARAMETER_PICO ((XrStructureType)1010007016)
#define XR_TYPE_SECURE_MR_PIPELINE_IO_PAIR_PICO ((XrStructureType)1010007017)
#define XR_TYPE_SECURE_MR_OPERATOR_IO_MAP_PICO ((XrStructureType)1010007018)
#define XR_TYPE_SECURE_MR_OPERATOR_SORT_MATRIX_PICO ((XrStructureType)1010007019)
#define XR_TYPE_SECURE_MR_OPERATOR_COLOR_CONVERT_PICO ((XrStructureType)1010007020)
#define XR_TYPE_SECURE_MR_OPERATOR_JAVASCRIPT_PICO ((XrStructureType)1010007021)

typedef enum XrSecureMrOperatorTypePICO {
	XR_SECURE_MR_OPERATOR_TYPE_UNKNOWN_PICO = 0,
	XR_SECURE_MR_OPERATOR_TYPE_ARITHMETIC_COMPOSE_PICO = 1,
	XR_SECURE_MR_OPERATOR_TYPE_ELEMENTWISE_MIN_PICO = 4,
	XR_SECURE_MR_OPERATOR_TYPE_ELEMENTWISE_MAX_PICO = 5,
	XR_SECURE_MR_OPERATOR_TYPE_ELEMENTWISE_MULTIPLY_PICO = 6,
	XR_SECURE_MR_OPERATOR_TYPE_CUSTOMIZED_COMPARE_PICO = 7,
	XR_SECURE_MR_OPERATOR_TYPE_ELEMENTWISE_OR_PICO = 8,
	XR_SECURE_MR_OPERATOR_TYPE_ELEMENTWISE_AND_PICO = 9,
	XR_SECURE_MR_OPERATOR_TYPE_ALL_PICO = 10,
	XR_SECURE_MR_OPERATOR_TYPE_ANY_PICO = 11,
	XR_SECURE_MR_OPERATOR_TYPE_NMS_PICO = 12,
	XR_SECURE_MR_OPERATOR_TYPE_SOLVE_P_N_P_PICO = 13,
	XR_SECURE_MR_OPERATOR_TYPE_GET_AFFINE_PICO = 14,
	XR_SECURE_MR_OPERATOR_TYPE_APPLY_AFFINE_PICO = 15,
	XR_SECURE_MR_OPERATOR_TYPE_APPLY_AFFINE_POINT_PICO = 16,
	XR_SECURE_MR_OPERATOR_TYPE_UV_TO_3D_IN_CAM_SPACE_PICO = 17,
	XR_SECURE_MR_OPERATOR_TYPE_ASSIGNMENT_PICO = 18,
	XR_SECURE_MR_OPERATOR_TYPE_RUN_MODEL_INFERENCE_PICO = 19,
	XR_SECURE_MR_OPERATOR_TYPE_NORMALIZE_PICO = 21,
	XR_SECURE_MR_OPERATOR_TYPE_CAMERA_SPACE_TO_WORLD_PICO = 22,
	XR_SECURE_MR_OPERATOR_TYPE_RECTIFIED_VST_ACCESS_PICO = 23,
	XR_SECURE_MR_OPERATOR_TYPE_ARGMAX_PICO = 24,
	XR_SECURE_MR_OPERATOR_TYPE_CONVERT_COLOR_PICO = 25,
	XR_SECURE_MR_OPERATOR_TYPE_SORT_VEC_PICO = 26,
	XR_SECURE_MR_OPERATOR_TYPE_INVERSION_PICO = 27,
	XR_SECURE_MR_OPERATOR_TYPE_GET_TRANSFORM_MAT_PICO = 28,
	XR_SECURE_MR_OPERATOR_TYPE_SORT_MAT_PICO = 29,
	XR_SECURE_MR_OPERATOR_TYPE_SWITCH_GLTF_RENDER_STATUS_PICO = 30,
	XR_SECURE_MR_OPERATOR_TYPE_UPDATE_GLTF_PICO = 31,
	XR_SECURE_MR_OPERATOR_TYPE_RENDER_TEXT_PICO = 32,
	XR_SECURE_MR_OPERATOR_TYPE_LOAD_TEXTURE_PICO = 33,
	XR_SECURE_MR_OPERATOR_TYPE_SVD_PICO = 34,
	XR_SECURE_MR_OPERATOR_TYPE_NORM_PICO = 35,
	XR_SECURE_MR_OPERATOR_TYPE_SWAP_HWC_CHW_PICO = 36,
	XR_SECURE_MR_OPERATOR_TYPE_JAVASCRIPT_PICO = 39,
	XR_SECURE_MR_OPERATOR_TYPE_MAX_ENUM_PICO = 0x7FFFFFFF
} XrSecureMrOperatorTypePICO;

typedef enum XrSecureMrModelEncodingPICO {
	XR_SECURE_MR_MODEL_ENCODING_FLOAT_32_PICO = 1,
	XR_SECURE_MR_MODEL_ENCODING_UFIXED_POINT8_PICO = 2,
	XR_SECURE_MR_MODEL_ENCODING_SFIXED_POINT8_PICO = 3,
	XR_SECURE_MR_MODEL_ENCODING_UFIXED_POINT16_PICO = 4,
	XR_SECURE_MR_MODEL_ENCODING_INT32_PICO = 5,
	XR_SECURE_MR_MODEL_ENCODING_MAX_ENUM_PICO = 0x7FFFFFFF
} XrSecureMrModelEncodingPICO;

typedef enum XrSecureMrModelTypePICO {
	XR_SECURE_MR_MODEL_TYPE_QNN_CONTEXT_BINARY_PICO = 1,
	XR_SECURE_MR_MODEL_TYPE_MAX_ENUM_PICO = 0x7FFFFFFF
} XrSecureMrModelTypePICO;

typedef enum XrSecureMrGltfOperatorAttributePICO {
	XR_SECURE_MR_GLTF_OPERATOR_ATTRIBUTE_TEXTURE_PICO = 1,
	XR_SECURE_MR_GLTF_OPERATOR_ATTRIBUTE_ANIMATION_PICO = 2,
	XR_SECURE_MR_GLTF_OPERATOR_ATTRIBUTE_WORLD_POSE_PICO = 3,
	XR_SECURE_MR_GLTF_OPERATOR_ATTRIBUTE_LOCAL_TRANSFORM_PICO = 4,
	XR_SECURE_MR_GLTF_OPERATOR_ATTRIBUTE_MATERIAL_METALLIC_FACTOR_PICO = 5,
	XR_SECURE_MR_GLTF_OPERATOR_ATTRIBUTE_MATERIAL_ROUGHNESS_FACTOR_PICO = 6,
	XR_SECURE_MR_GLTF_OPERATOR_ATTRIBUTE_MATERIAL_OCCLUSION_MAP_TEXTURE_PICO = 7,
	XR_SECURE_MR_GLTF_OPERATOR_ATTRIBUTE_MATERIAL_BASE_COLOR_FACTOR_PICO = 8,
	XR_SECURE_MR_GLTF_OPERATOR_ATTRIBUTE_MATERIAL_EMISSIVE_FACTOR_PICO = 9,
	XR_SECURE_MR_GLTF_OPERATOR_ATTRIBUTE_MATERIAL_EMISSIVE_STRENGTH_PICO = 10,
	XR_SECURE_MR_GLTF_OPERATOR_ATTRIBUTE_MATERIAL_EMISSIVE_TEXTURE_PICO = 11,
	XR_SECURE_MR_GLTF_OPERATOR_ATTRIBUTE_MATERIAL_BASE_COLOR_TEXTURE_PICO = 12,
	XR_SECURE_MR_GLTF_OPERATOR_ATTRIBUTE_MATERIAL_NORMAL_MAP_TEXTURE_PICO = 13,
	XR_SECURE_MR_GLTF_OPERATOR_ATTRIBUTE_MATERIAL_METALLIC_ROUGHNESS_TEXTURE_PICO = 14,
	XR_SECURE_MR_GLTF_OPERATOR_ATTRIBUTE_MAX_ENUM_PICO = 0x7FFFFFFF
} XrSecureMrGltfOperatorAttributePICO;

typedef enum XrSecureMrFontTypefacePICO {
	XR_SECURE_MR_FONT_TYPEFACE_DEFAULT_PICO = 1,
	XR_SECURE_MR_FONT_TYPEFACE_SANS_SERIF_PICO = 2,
	XR_SECURE_MR_FONT_TYPEFACE_SERIF_PICO = 3,
	XR_SECURE_MR_FONT_TYPEFACE_MONOSPACE_PICO = 4,
	XR_SECURE_MR_FONT_TYPEFACE_BOLD_PICO = 5,
	XR_SECURE_MR_FONT_TYPEFACE_ITALIC_PICO = 6,
	XR_SECURE_MR_FONT_TYPEFACE_MAX_ENUM_PICO = 0x7FFFFFFF
} XrSecureMrFontTypefacePICO;

typedef enum XrSecureMrNormalizeTypePICO {
	XR_SECURE_MR_NORMALIZE_TYPE_L1_PICO = 1,
	XR_SECURE_MR_NORMALIZE_TYPE_L2_PICO = 2,
	XR_SECURE_MR_NORMALIZE_TYPE_INF_PICO = 3,
	XR_SECURE_MR_NORMALIZE_TYPE_MINMAX_PICO = 4,
	XR_SECURE_MR_NORMALIZE_TYPE_MAX_ENUM_PICO = 0x7FFFFFFF
} XrSecureMrNormalizeTypePICO;

typedef enum XrSecureMrTensorDataTypePICO {
	XR_SECURE_MR_TENSOR_DATA_TYPE_UINT8_PICO = 1,
	XR_SECURE_MR_TENSOR_DATA_TYPE_INT8_PICO = 2,
	XR_SECURE_MR_TENSOR_DATA_TYPE_UINT16_PICO = 3,
	XR_SECURE_MR_TENSOR_DATA_TYPE_INT16_PICO = 4,
	XR_SECURE_MR_TENSOR_DATA_TYPE_INT32_PICO = 5,
	XR_SECURE_MR_TENSOR_DATA_TYPE_FLOAT32_PICO = 6,
	XR_SECURE_MR_TENSOR_DATA_TYPE_FLOAT64_PICO = 7,
	XR_SECURE_MR_TENSOR_DATA_TYPE_DYNAMIC_TEXTURE_UINT8_PICO = 8,
	XR_SECURE_MR_TENSOR_DATA_TYPE_DYNAMIC_TEXTURE_FLOAT32_PICO = 9,
	XR_SECURE_MR_TENSOR_DATA_TYPE_MAX_ENUM_PICO = 0x7FFFFFFF
} XrSecureMrTensorDataTypePICO;

typedef enum XrSecureMrTensorTypePICO {
	XR_SECURE_MR_TENSOR_TYPE_POINT_PICO = 1,
	XR_SECURE_MR_TENSOR_TYPE_SCALAR_PICO = 2,
	XR_SECURE_MR_TENSOR_TYPE_SLICE_PICO = 3,
	XR_SECURE_MR_TENSOR_TYPE_COLOR_PICO = 4,
	XR_SECURE_MR_TENSOR_TYPE_TIMESTAMP_PICO = 5,
	XR_SECURE_MR_TENSOR_TYPE_MAT_PICO = 6,
	XR_SECURE_MR_TENSOR_TYPE_GLTF_PICO = 7,
	XR_SECURE_MR_TENSOR_TYPE_MAT_DYNAMIC_TEXTURE_PICO = 8,
	XR_SECURE_MR_TENSOR_TYPE_MAX_ENUM_PICO = 0x7FFFFFFF
} XrSecureMrTensorTypePICO;

typedef enum XrSecureMrComparisonPICO {
	XR_SECURE_MR_COMPARISON_UNKNOWN_PICO = 0,
	XR_SECURE_MR_COMPARISON_LARGER_THAN_PICO = 1,
	XR_SECURE_MR_COMPARISON_SMALLER_THAN_PICO = 2,
	XR_SECURE_MR_COMPARISON_SMALLER_OR_EQUAL_PICO = 3,
	XR_SECURE_MR_COMPARISON_LARGER_OR_EQUAL_PICO = 4,
	XR_SECURE_MR_COMPARISON_EQUAL_TO_PICO = 5,
	XR_SECURE_MR_COMPARISON_NOT_EQUAL_PICO = 6,
	XR_SECURE_MR_COMPARISON_MAX_ENUM_PICO = 0x7FFFFFFF
} XrSecureMrComparisonPICO;

typedef enum XrSecureMrMatrixSortTypePICO {
	XR_SECURE_MR_MATRIX_SORT_TYPE_COLUMN_PICO = 1,
	XR_SECURE_MR_MATRIX_SORT_TYPE_ROW_PICO = 2,
	XR_SECURE_MR_MATRIX_SORT_TYPE_MAX_ENUM_PICO = 0x7FFFFFFF
} XrSecureMrMatrixSortTypePICO;

typedef struct XrSecureMrFrameworkCreateInfoPICO {
	XrStructureType type;
	const void *XR_MAY_ALIAS next;
	int32_t width;
	int32_t height;
} XrSecureMrFrameworkCreateInfoPICO;

typedef struct XrSecureMrPipelineCreateInfoPICO {
	XrStructureType type;
	const void *XR_MAY_ALIAS next;
} XrSecureMrPipelineCreateInfoPICO;

typedef struct XR_MAY_ALIAS XrSecureMrOperatorBaseHeaderPICO {
	XrStructureType type;
	const void *XR_MAY_ALIAS next;
} XrSecureMrOperatorBaseHeaderPICO;

typedef struct XrSecureMrOperatorCreateInfoPICO {
	XrStructureType type;
	const void *XR_MAY_ALIAS next;
	XrSecureMrOperatorBaseHeaderPICO *operatorInfo;
	XrSecureMrOperatorTypePICO operatorType;
} XrSecureMrOperatorCreateInfoPICO;

typedef struct XrSecureMrOperatorIOMapPICO {
	XrStructureType type;
	const void *XR_MAY_ALIAS next;
	XrSecureMrModelEncodingPICO encodingType;
	char nodeName[XR_MAX_OPERATOR_NODE_NAME_PICO];
	char operatorIOName[XR_MAX_OPERATOR_NODE_NAME_PICO];
} XrSecureMrOperatorIOMapPICO;

typedef struct XrSecureMrOperatorModelPICO {
	XrStructureType type;
	const void *XR_MAY_ALIAS next;
	uint32_t modelInputCount;
	XrSecureMrOperatorIOMapPICO *modelInputs;
	uint32_t modelOutputCount;
	XrSecureMrOperatorIOMapPICO *modelOutputs;
	uint32_t bufferSize;
	void *XR_MAY_ALIAS buffer;
	XrSecureMrModelTypePICO modelType;
	const char *modelName;
} XrSecureMrOperatorModelPICO;

typedef struct XrSecureMrOperatorUpdateGltfPICO {
	XrStructureType type;
	const void *XR_MAY_ALIAS next;
	XrSecureMrGltfOperatorAttributePICO attribute;
} XrSecureMrOperatorUpdateGltfPICO;

typedef struct XrSecureMrOperatorRenderTextPICO {
	XrStructureType type;
	const void *XR_MAY_ALIAS next;
	XrSecureMrFontTypefacePICO typeface;
	const char *languageAndLocale;
	int32_t width;
	int32_t height;
} XrSecureMrOperatorRenderTextPICO;

typedef struct XrSecureMrOperatorArithmeticComposePICO {
	XrStructureType type;
	const void *XR_MAY_ALIAS next;
	char configText[XR_MAX_ARITHMETIC_COMPOSE_OPERATOR_CONFIG_LENGTH_PICO];
} XrSecureMrOperatorArithmeticComposePICO;

typedef struct XrSecureMrOperatorNormalizePICO {
	XrStructureType type;
	const void *XR_MAY_ALIAS next;
	XrSecureMrNormalizeTypePICO normalizeType;
} XrSecureMrOperatorNormalizePICO;

typedef struct XrSecureMrOperatorNonMaximumSuppressionPICO {
	XrStructureType type;
	const void *XR_MAY_ALIAS next;
	float threshold;
} XrSecureMrOperatorNonMaximumSuppressionPICO;

typedef struct XrSecureMrTensorBufferPICO {
	XrStructureType type;
	const void *XR_MAY_ALIAS next;
	uint32_t bufferSize;
	void *XR_MAY_ALIAS buffer;
} XrSecureMrTensorBufferPICO;

typedef struct XR_MAY_ALIAS XrSecureMrTensorCreateInfoBaseHeaderPICO {
	XrStructureType type;
	const void *XR_MAY_ALIAS next;
	XrBool32 placeHolder;
} XrSecureMrTensorCreateInfoBaseHeaderPICO;

typedef struct XrSecureMrTensorFormatPICO {
	XrSecureMrTensorDataTypePICO dataType;
	int8_t channel;
	XrSecureMrTensorTypePICO tensorType;
} XrSecureMrTensorFormatPICO;

typedef struct XrSecureMrTensorCreateInfoShapePICO {
	XrStructureType type;
	const void *XR_MAY_ALIAS next;
	XrBool32 placeHolder;
	uint32_t dimensionsCount;
	void *XR_MAY_ALIAS dimensions;
	XrSecureMrTensorFormatPICO *format;
} XrSecureMrTensorCreateInfoShapePICO;

typedef struct XrSecureMrTensorCreateInfoGltfPICO {
	XrStructureType type;
	const void *XR_MAY_ALIAS next;
	XrBool32 placeHolder;
	uint32_t bufferSize;
	void *XR_MAY_ALIAS buffer;
} XrSecureMrTensorCreateInfoGltfPICO;

typedef struct XrSecureMrOperatorUVTo3DPICO {
	XrStructureType type;
	const void *XR_MAY_ALIAS next;
} XrSecureMrOperatorUVTo3DPICO;

typedef struct XrSecureMrPipelineIOPairPICO {
	XrStructureType type;
	const void *XR_MAY_ALIAS next;
	XrSecureMrPipelineTensorPICO localPlaceHolderTensor;
	XrSecureMrTensorPICO globalTensor;
} XrSecureMrPipelineIOPairPICO;

typedef struct XrSecureMrPipelineExecuteParameterPICO {
	XrStructureType type;
	const void *XR_MAY_ALIAS next;
	XrSecureMrPipelineRunPICO pipelineRunToBeWaited;
	XrSecureMrTensorPICO conditionTensor;
	uint32_t pairCount;
	XrSecureMrPipelineIOPairPICO *pipelineIOPair;
} XrSecureMrPipelineExecuteParameterPICO;

typedef struct XrSecureMrOperatorComparisonPICO {
	XrStructureType type;
	const void *XR_MAY_ALIAS next;
	XrSecureMrComparisonPICO comparison;
} XrSecureMrOperatorComparisonPICO;

typedef struct XrSecureMrOperatorSortMatrixPICO {
	XrStructureType type;
	const void *XR_MAY_ALIAS next;
	XrSecureMrMatrixSortTypePICO sortType;
} XrSecureMrOperatorSortMatrixPICO;

typedef struct XrSecureMrOperatorColorConvertPICO {
	XrStructureType type;
	const void *XR_MAY_ALIAS next;
	int32_t convert;
} XrSecureMrOperatorColorConvertPICO;

typedef struct XrSecureMrOperatorJavascriptPICO {
	XrStructureType type;
	const void *XR_MAY_ALIAS next;
	char *configText;
	int32_t configLength;
} XrSecureMrOperatorJavascriptPICO;

typedef XrResult(XRAPI_PTR *PFN_xrCreateSecureMrFrameworkPICO)(XrSession session, const XrSecureMrFrameworkCreateInfoPICO *createInfo, XrSecureMrFrameworkPICO *framework);
typedef XrResult(XRAPI_PTR *PFN_xrDestroySecureMrFrameworkPICO)(XrSecureMrFrameworkPICO framework);
typedef XrResult(XRAPI_PTR *PFN_xrCreateSecureMrPipelinePICO)(XrSecureMrFrameworkPICO framework, const XrSecureMrPipelineCreateInfoPICO *createInfo, XrSecureMrPipelinePICO *pipeline);
typedef XrResult(XRAPI_PTR *PFN_xrDestroySecureMrPipelinePICO)(XrSecureMrPipelinePICO pipeline);
typedef XrResult(XRAPI_PTR *PFN_xrCreateSecureMrOperatorPICO)(XrSecureMrPipelinePICO pipeline, const XrSecureMrOperatorCreateInfoPICO *createInfo, XrSecureMrOperatorPICO *secureMrOperator);
typedef XrResult(XRAPI_PTR *PFN_xrCreateSecureMrTensorPICO)(XrSecureMrFrameworkPICO framework, const XrSecureMrTensorCreateInfoBaseHeaderPICO *createInfo, XrSecureMrTensorPICO *globalTensor);
typedef XrResult(XRAPI_PTR *PFN_xrDestroySecureMrTensorPICO)(XrSecureMrTensorPICO globalTensor);
typedef XrResult(XRAPI_PTR *PFN_xrCreateSecureMrPipelineTensorPICO)(XrSecureMrPipelinePICO pipeline, const XrSecureMrTensorCreateInfoBaseHeaderPICO *createInfo, XrSecureMrPipelineTensorPICO *pipelineTensor);
typedef XrResult(XRAPI_PTR *PFN_xrResetSecureMrTensorPICO)(XrSecureMrTensorPICO tensor, XrSecureMrTensorBufferPICO *tensorBuffer);
typedef XrResult(XRAPI_PTR *PFN_xrResetSecureMrPipelineTensorPICO)(XrSecureMrPipelinePICO pipeline, XrSecureMrPipelineTensorPICO tensor, XrSecureMrTensorBufferPICO *tensorBuffer);
typedef XrResult(XRAPI_PTR *PFN_xrSetSecureMrOperatorOperandByNamePICO)(XrSecureMrPipelinePICO pipeline, XrSecureMrOperatorPICO tensorOperator, XrSecureMrPipelineTensorPICO pipelineTensor, const char *inputName);
typedef XrResult(XRAPI_PTR *PFN_xrSetSecureMrOperatorOperandByIndexPICO)(XrSecureMrPipelinePICO pipeline, XrSecureMrOperatorPICO tensorOperator, XrSecureMrPipelineTensorPICO pipelineTensor, int32_t index);
typedef XrResult(XRAPI_PTR *PFN_xrExecuteSecureMrPipelinePICO)(XrSecureMrPipelinePICO pipeline, const XrSecureMrPipelineExecuteParameterPICO *parameter, XrSecureMrPipelineRunPICO *pipelineRun);
typedef XrResult(XRAPI_PTR *PFN_xrSetSecureMrOperatorResultByNamePICO)(XrSecureMrPipelinePICO pipeline, XrSecureMrOperatorPICO tensorOperator, XrSecureMrPipelineTensorPICO pipelineTensor, const char *name);
typedef XrResult(XRAPI_PTR *PFN_xrSetSecureMrOperatorResultByIndexPICO)(XrSecureMrPipelinePICO pipeline, XrSecureMrOperatorPICO tensorOperator, XrSecureMrPipelineTensorPICO pipelineTensor, int32_t index);
#endif // XR_PICO_secure_mixed_reality

#ifndef XR_PICO_readback_tensor
#define XR_PICO_readback_tensor 1
#define XR_PICO_readback_tensor_SPEC_VERSION 2
#define XR_PICO_READBACK_TENSOR_EXTENSION_NAME "XR_PICO_readback_tensor"

XR_DEFINE_HANDLE(XrReadbackTexturePICO)

#define XR_TYPE_READBACK_TENSOR_BUFFER_PICO ((XrStructureType)1010027000)
#define XR_TYPE_CREATE_BUFFER_FROM_GLOBAL_TENSOR_COMPLETION_PICO ((XrStructureType)1010027001)
#define XR_TYPE_CREATE_TEXTURE_FROM_GLOBAL_TENSOR_COMPLETION_PICO ((XrStructureType)1010027002)
#define XR_TYPE_READBACK_TEXTURE_IMAGE_VULKAN_PICO ((XrStructureType)1010028000)
#define XR_TYPE_READBACK_TEXTURE_IMAGE_OPENGL_PICO ((XrStructureType)1010029000)

typedef struct XrReadbackTensorBufferPICO {
	XrStructureType type;
	const void *XR_MAY_ALIAS next;
	uint32_t bufferCapacityInput;
	uint32_t bufferCountOutput;
	void *XR_MAY_ALIAS buffer;
} XrReadbackTensorBufferPICO;

typedef struct XrCreateBufferFromGlobalTensorCompletionPICO {
	XrStructureType type;
	void *XR_MAY_ALIAS next;
	XrResult futureResult;
	XrReadbackTensorBufferPICO *tensorBuffer;
} XrCreateBufferFromGlobalTensorCompletionPICO;

typedef struct XrCreateTextureFromGlobalTensorCompletionPICO {
	XrStructureType type;
	void *XR_MAY_ALIAS next;
	XrResult futureResult;
	XrReadbackTexturePICO texture;
} XrCreateTextureFromGlobalTensorCompletionPICO;

typedef struct XR_MAY_ALIAS XrReadbackTextureImageBaseHeaderPICO {
	XrStructureType type;
	const void *XR_MAY_ALIAS next;
} XrReadbackTextureImageBaseHeaderPICO;

typedef XrResult(XRAPI_PTR *PFN_xrCreateBufferFromGlobalTensorAsyncPICO)(XrSecureMrTensorPICO tensor, XrFutureEXT *future);
typedef XrResult(XRAPI_PTR *PFN_xrCreateBufferFromGlobalTensorCompletePICO)(XrSecureMrTensorPICO tensor, XrFutureEXT future, XrCreateBufferFromGlobalTensorCompletionPICO *completion);
typedef XrResult(XRAPI_PTR *PFN_xrCreateTextureFromGlobalTensorAsyncPICO)(XrSecureMrTensorPICO tensor, XrFutureEXT *future);
typedef XrResult(XRAPI_PTR *PFN_xrCreateTextureFromGlobalTensorCompletePICO)(XrSecureMrTensorPICO tensor, XrFutureEXT future, XrCreateTextureFromGlobalTensorCompletionPICO *completion);
typedef XrResult(XRAPI_PTR *PFN_xrGetReadbackTextureImagePICO)(XrReadbackTexturePICO readbackTexture, XrReadbackTextureImageBaseHeaderPICO *img);
typedef XrResult(XRAPI_PTR *PFN_xrReleaseReadbackTexturePICO)(XrReadbackTexturePICO readbackTexture);
#endif // XR_PICO_readback_tensor
