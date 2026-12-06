#pragma once

#include <openxr/openxr.h>

#include <godot_cpp/classes/open_xr_extension_wrapper.hpp>
#include <godot_cpp/core/math.hpp>
#include <godot_cpp/templates/hash_map.hpp>
#include <godot_cpp/templates/local_vector.hpp>
#include <godot_cpp/variant/array.hpp>
#include <godot_cpp/variant/dictionary.hpp>
#include <godot_cpp/variant/packed_byte_array.hpp>
#include <godot_cpp/variant/packed_int32_array.hpp>
#include <godot_cpp/variant/string.hpp>

#include "openxr_pico_securemr_defs.h"
#include "xr_bd_util.h"

using namespace godot;

class OpenXRPicoSecureMrExtension : public OpenXRExtensionWrapper {
	GDCLASS(OpenXRPicoSecureMrExtension, OpenXRExtensionWrapper);

public:
	enum TensorDataType {
		TENSOR_UINT8 = XR_SECURE_MR_TENSOR_DATA_TYPE_UINT8_PICO,
		TENSOR_INT8 = XR_SECURE_MR_TENSOR_DATA_TYPE_INT8_PICO,
		TENSOR_UINT16 = XR_SECURE_MR_TENSOR_DATA_TYPE_UINT16_PICO,
		TENSOR_INT16 = XR_SECURE_MR_TENSOR_DATA_TYPE_INT16_PICO,
		TENSOR_INT32 = XR_SECURE_MR_TENSOR_DATA_TYPE_INT32_PICO,
		TENSOR_FLOAT32 = XR_SECURE_MR_TENSOR_DATA_TYPE_FLOAT32_PICO,
	};

	enum TensorUsage {
		USAGE_POINT = XR_SECURE_MR_TENSOR_TYPE_POINT_PICO,
		USAGE_SCALAR = XR_SECURE_MR_TENSOR_TYPE_SCALAR_PICO,
		USAGE_SLICE = XR_SECURE_MR_TENSOR_TYPE_SLICE_PICO,
		USAGE_COLOR = XR_SECURE_MR_TENSOR_TYPE_COLOR_PICO,
		USAGE_TIMESTAMP = XR_SECURE_MR_TENSOR_TYPE_TIMESTAMP_PICO,
		USAGE_MAT = XR_SECURE_MR_TENSOR_TYPE_MAT_PICO,
	};

	enum ModelEncoding {
		MODEL_ENCODING_FLOAT_32 = XR_SECURE_MR_MODEL_ENCODING_FLOAT_32_PICO,
		MODEL_ENCODING_UFIXED_POINT8 = XR_SECURE_MR_MODEL_ENCODING_UFIXED_POINT8_PICO,
		MODEL_ENCODING_SFIXED_POINT8 = XR_SECURE_MR_MODEL_ENCODING_SFIXED_POINT8_PICO,
		MODEL_ENCODING_UFIXED_POINT16 = XR_SECURE_MR_MODEL_ENCODING_UFIXED_POINT16_PICO,
		MODEL_ENCODING_INT32 = XR_SECURE_MR_MODEL_ENCODING_INT32_PICO,
	};

	static OpenXRPicoSecureMrExtension *get_singleton();

	OpenXRPicoSecureMrExtension();
	virtual ~OpenXRPicoSecureMrExtension() override;

	Dictionary _get_requested_extensions(uint64_t p_xr_version) override;
	void _on_instance_created(uint64_t p_instance) override;
	void _on_instance_destroyed() override;
	void _on_session_created(uint64_t p_session) override;
	void _on_session_destroyed() override;
	void _on_state_ready() override;
	void _on_state_stopping() override;
	void _on_process() override;

	bool is_secure_mr_supported() const;
	bool is_readback_supported() const;
	bool is_session_ready() const;
	bool is_framework_initialized() const;

	bool initialize_framework(int p_width = 512, int p_height = 512);
	void shutdown_framework();

	bool create_vst_model_pipeline(
			const PackedByteArray &p_model_bytes,
			const String &p_model_name,
			int p_width,
			int p_height,
			const String &p_input_node_name,
			const Array &p_output_specs,
			bool p_convert_input_to_fp32 = true,
			int p_input_encoding = MODEL_ENCODING_FLOAT_32);

	bool execute_model_pipeline();
	bool request_tensor_readback(const String &p_tensor_name);

	String get_last_error() const;
	Dictionary get_diagnostics() const;

protected:
	static void _bind_methods();

private:
	struct TensorRecord {
		String name;
		XrSecureMrTensorPICO global_handle = XR_NULL_HANDLE;
		XrSecureMrPipelineTensorPICO placeholder_handle = (XrSecureMrPipelineTensorPICO)0;
		PackedInt32Array dimensions;
		int channels = 1;
		int data_type = TENSOR_FLOAT32;
		int usage = USAGE_MAT;
	};

	struct PendingReadback {
		XrFutureEXT future = XR_NULL_FUTURE_EXT;
		String tensor_name;
		XrSecureMrTensorPICO tensor_handle = XR_NULL_HANDLE;
	};

	static OpenXRPicoSecureMrExtension *singleton;

	HashMap<String, bool *> request_extensions;
	bool ext_future = false;
	bool ext_secure_mr = false;
	bool ext_readback = false;

	bool funcs_initialized = false;
	bool readback_initialized = false;
	bool session_ready = false;

	XrSecureMrFrameworkPICO framework = XR_NULL_HANDLE;
	XrSecureMrPipelinePICO model_pipeline = XR_NULL_HANDLE;
	XrSecureMrPipelineRunPICO last_pipeline_run = (XrSecureMrPipelineRunPICO)XR_PIPELINE_RUN_IDLE_PICO;

	HashMap<String, TensorRecord> tensors;
	LocalVector<PendingReadback> pending_readbacks;
	String last_error;
	int executions_count = 0;

	EXT_PROTO_XRRESULT_FUNC3(xrPollFutureEXT, (XrInstance), instance, (const XrFuturePollInfoEXT *), pollInfo, (XrFuturePollResultEXT *), pollResult);
	EXT_PROTO_XRRESULT_FUNC2(xrCancelFutureEXT, (XrInstance), instance, (const XrFutureCancelInfoEXT *), cancelInfo);

	EXT_PROTO_XRRESULT_FUNC3(xrCreateSecureMrFrameworkPICO, (XrSession), session, (const XrSecureMrFrameworkCreateInfoPICO *), createInfo, (XrSecureMrFrameworkPICO *), framework);
	EXT_PROTO_XRRESULT_FUNC1(xrDestroySecureMrFrameworkPICO, (XrSecureMrFrameworkPICO), framework);
	EXT_PROTO_XRRESULT_FUNC3(xrCreateSecureMrPipelinePICO, (XrSecureMrFrameworkPICO), framework, (const XrSecureMrPipelineCreateInfoPICO *), createInfo, (XrSecureMrPipelinePICO *), pipeline);
	EXT_PROTO_XRRESULT_FUNC1(xrDestroySecureMrPipelinePICO, (XrSecureMrPipelinePICO), pipeline);
	EXT_PROTO_XRRESULT_FUNC3(xrCreateSecureMrOperatorPICO, (XrSecureMrPipelinePICO), pipeline, (const XrSecureMrOperatorCreateInfoPICO *), createInfo, (XrSecureMrOperatorPICO *), secureMrOperator);
	EXT_PROTO_XRRESULT_FUNC3(xrCreateSecureMrTensorPICO, (XrSecureMrFrameworkPICO), framework, (const XrSecureMrTensorCreateInfoBaseHeaderPICO *), createInfo, (XrSecureMrTensorPICO *), globalTensor);
	EXT_PROTO_XRRESULT_FUNC1(xrDestroySecureMrTensorPICO, (XrSecureMrTensorPICO), globalTensor);
	EXT_PROTO_XRRESULT_FUNC3(xrCreateSecureMrPipelineTensorPICO, (XrSecureMrPipelinePICO), pipeline, (const XrSecureMrTensorCreateInfoBaseHeaderPICO *), createInfo, (XrSecureMrPipelineTensorPICO *), pipelineTensor);
	EXT_PROTO_XRRESULT_FUNC4(xrSetSecureMrOperatorOperandByNamePICO, (XrSecureMrPipelinePICO), pipeline, (XrSecureMrOperatorPICO), tensorOperator, (XrSecureMrPipelineTensorPICO), pipelineTensor, (const char *), inputName);
	EXT_PROTO_XRRESULT_FUNC4(xrSetSecureMrOperatorResultByNamePICO, (XrSecureMrPipelinePICO), pipeline, (XrSecureMrOperatorPICO), tensorOperator, (XrSecureMrPipelineTensorPICO), pipelineTensor, (const char *), name);
	EXT_PROTO_XRRESULT_FUNC3(xrExecuteSecureMrPipelinePICO, (XrSecureMrPipelinePICO), pipeline, (const XrSecureMrPipelineExecuteParameterPICO *), parameter, (XrSecureMrPipelineRunPICO *), pipelineRun);

	EXT_PROTO_XRRESULT_FUNC2(xrCreateBufferFromGlobalTensorAsyncPICO, (XrSecureMrTensorPICO), tensor, (XrFutureEXT *), future);
	EXT_PROTO_XRRESULT_FUNC3(xrCreateBufferFromGlobalTensorCompletePICO, (XrSecureMrTensorPICO), tensor, (XrFutureEXT), future, (XrCreateBufferFromGlobalTensorCompletionPICO *), completion);

	bool _initialize_secure_mr_functions();
	bool _create_tensor_pair(const String &p_name, const PackedInt32Array &p_dims, int p_channels, int p_data_type, int p_usage);
	void _cancel_pending_readbacks();
	void _destroy_framework_objects();
	void _set_error(const String &p_msg, XrResult p_result = XR_SUCCESS);
};

VARIANT_ENUM_CAST(OpenXRPicoSecureMrExtension::TensorDataType);
VARIANT_ENUM_CAST(OpenXRPicoSecureMrExtension::TensorUsage);
VARIANT_ENUM_CAST(OpenXRPicoSecureMrExtension::ModelEncoding);
