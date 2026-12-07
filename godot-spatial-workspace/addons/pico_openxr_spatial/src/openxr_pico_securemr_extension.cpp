#include "openxr_pico_securemr_extension.h"

#include <cstring>

#include <godot_cpp/classes/open_xrapi_extension.hpp>
#include <godot_cpp/core/class_db.hpp>
#include <godot_cpp/core/error_macros.hpp>
#include <godot_cpp/variant/char_string.hpp>
#include <godot_cpp/variant/utility_functions.hpp>

using namespace godot;

OpenXRPicoSecureMrExtension *OpenXRPicoSecureMrExtension::singleton = nullptr;

OpenXRPicoSecureMrExtension *OpenXRPicoSecureMrExtension::get_singleton() {
	if (singleton == nullptr) {
		singleton = memnew(OpenXRPicoSecureMrExtension());
	}
	return singleton;
}

OpenXRPicoSecureMrExtension::OpenXRPicoSecureMrExtension() :
		OpenXRExtensionWrapper() {
	ERR_FAIL_COND_MSG(singleton != nullptr, "An OpenXRPicoSecureMrExtension singleton already exists.");
	singleton = this;

	request_extensions[XR_EXT_FUTURE_EXTENSION_NAME] = &ext_future;
	request_extensions[XR_PICO_SECURE_MIXED_REALITY_EXTENSION_NAME] = &ext_secure_mr;
	request_extensions[XR_PICO_READBACK_TENSOR_EXTENSION_NAME] = &ext_readback;
}

OpenXRPicoSecureMrExtension::~OpenXRPicoSecureMrExtension() {
	pending_readbacks.clear();
	tensors.clear();
	model_pipeline = XR_NULL_HANDLE;
	framework = XR_NULL_HANDLE;
	funcs_initialized = false;
	readback_initialized = false;
	session_ready = false;
	if (singleton == this) {
		singleton = nullptr;
	}
}

void OpenXRPicoSecureMrExtension::_bind_methods() {
	ClassDB::bind_method(D_METHOD("is_secure_mr_supported"), &OpenXRPicoSecureMrExtension::is_secure_mr_supported);
	ClassDB::bind_method(D_METHOD("is_readback_supported"), &OpenXRPicoSecureMrExtension::is_readback_supported);
	ClassDB::bind_method(D_METHOD("is_session_ready"), &OpenXRPicoSecureMrExtension::is_session_ready);
	ClassDB::bind_method(D_METHOD("is_framework_initialized"), &OpenXRPicoSecureMrExtension::is_framework_initialized);

	ClassDB::bind_method(D_METHOD("initialize_framework", "width", "height"), &OpenXRPicoSecureMrExtension::initialize_framework, DEFVAL(512), DEFVAL(512));
	ClassDB::bind_method(D_METHOD("shutdown_framework"), &OpenXRPicoSecureMrExtension::shutdown_framework);

	ClassDB::bind_method(
			D_METHOD("create_vst_model_pipeline", "model_bytes", "model_name", "width", "height", "input_node_name", "output_specs", "convert_input_to_fp32", "input_encoding"),
			&OpenXRPicoSecureMrExtension::create_vst_model_pipeline,
			DEFVAL(true),
			DEFVAL(MODEL_ENCODING_FLOAT_32));
	ClassDB::bind_method(D_METHOD("execute_model_pipeline"), &OpenXRPicoSecureMrExtension::execute_model_pipeline);
	ClassDB::bind_method(D_METHOD("request_tensor_readback", "tensor_name"), &OpenXRPicoSecureMrExtension::request_tensor_readback);

	ClassDB::bind_method(D_METHOD("get_last_error"), &OpenXRPicoSecureMrExtension::get_last_error);
	ClassDB::bind_method(D_METHOD("get_diagnostics"), &OpenXRPicoSecureMrExtension::get_diagnostics);

	BIND_ENUM_CONSTANT(TENSOR_UINT8);
	BIND_ENUM_CONSTANT(TENSOR_INT8);
	BIND_ENUM_CONSTANT(TENSOR_UINT16);
	BIND_ENUM_CONSTANT(TENSOR_INT16);
	BIND_ENUM_CONSTANT(TENSOR_INT32);
	BIND_ENUM_CONSTANT(TENSOR_FLOAT32);

	BIND_ENUM_CONSTANT(USAGE_POINT);
	BIND_ENUM_CONSTANT(USAGE_SCALAR);
	BIND_ENUM_CONSTANT(USAGE_SLICE);
	BIND_ENUM_CONSTANT(USAGE_COLOR);
	BIND_ENUM_CONSTANT(USAGE_TIMESTAMP);
	BIND_ENUM_CONSTANT(USAGE_MAT);

	BIND_ENUM_CONSTANT(MODEL_ENCODING_FLOAT_32);
	BIND_ENUM_CONSTANT(MODEL_ENCODING_UFIXED_POINT8);
	BIND_ENUM_CONSTANT(MODEL_ENCODING_SFIXED_POINT8);
	BIND_ENUM_CONSTANT(MODEL_ENCODING_UFIXED_POINT16);
	BIND_ENUM_CONSTANT(MODEL_ENCODING_INT32);

	ADD_SIGNAL(MethodInfo("session_ready"));
	ADD_SIGNAL(MethodInfo("tensor_readback_ready", PropertyInfo(Variant::STRING, "tensor_name"), PropertyInfo(Variant::PACKED_BYTE_ARRAY, "data"), PropertyInfo(Variant::DICTIONARY, "meta")));
	ADD_SIGNAL(MethodInfo("readback_failed", PropertyInfo(Variant::STRING, "tensor_name"), PropertyInfo(Variant::INT, "xr_result")));
}

Dictionary OpenXRPicoSecureMrExtension::_get_requested_extensions(uint64_t p_xr_version) {
	Dictionary result;
	for (const KeyValue<String, bool *> &ext : request_extensions) {
		result[ext.key] = (Variant) reinterpret_cast<uint64_t>(ext.value);
	}
	return result;
}

void OpenXRPicoSecureMrExtension::_on_instance_created(uint64_t p_instance) {
	funcs_initialized = false;
	readback_initialized = false;
	if (!ext_secure_mr) {
		return;
	}
	if (!_initialize_secure_mr_functions()) {
		_set_error("Failed to resolve XR_PICO_secure_mixed_reality functions.");
		funcs_initialized = false;
		return;
	}
	funcs_initialized = true;
}

void OpenXRPicoSecureMrExtension::_on_instance_destroyed() {
	_cancel_pending_readbacks();
	_destroy_framework_objects();
	ext_future = false;
	ext_secure_mr = false;
	ext_readback = false;
	funcs_initialized = false;
	readback_initialized = false;
	session_ready = false;
}

void OpenXRPicoSecureMrExtension::_on_session_created(uint64_t p_session) {
}

void OpenXRPicoSecureMrExtension::_on_session_destroyed() {
	session_ready = false;
	_cancel_pending_readbacks();
	_destroy_framework_objects();
}

void OpenXRPicoSecureMrExtension::_on_state_ready() {
	session_ready = true;
	emit_signal("session_ready");
}

void OpenXRPicoSecureMrExtension::_on_state_stopping() {
	session_ready = false;
}

void OpenXRPicoSecureMrExtension::_on_process() {
	if (!readback_initialized || pending_readbacks.size() == 0) {
		return;
	}
	Ref<OpenXRAPIExtension> api = get_openxr_api();
	if (api.is_null() || !api->is_initialized()) {
		return;
	}
	XrInstance instance = (XrInstance)api->get_instance();
	if (instance == XR_NULL_HANDLE) {
		return;
	}

	for (int64_t i = (int64_t)pending_readbacks.size() - 1; i >= 0; --i) {
		PendingReadback pr = pending_readbacks[i];

		XrFuturePollInfoEXT poll_info{};
		poll_info.type = XR_TYPE_FUTURE_POLL_INFO_EXT;
		poll_info.future = pr.future;

		XrFuturePollResultEXT poll_result{};
		poll_result.type = XR_TYPE_FUTURE_POLL_RESULT_EXT;

		XrResult res = xrPollFutureEXT(instance, &poll_info, &poll_result);
		if (XR_FAILED(res)) {
			_set_error("Readback xrPollFutureEXT failed", res);
			pending_readbacks.remove_at(i);
			emit_signal("readback_failed", pr.tensor_name, (int)res);
			continue;
		}
		if (poll_result.state != XR_FUTURE_STATE_READY_EXT) {
			continue;
		}

		pending_readbacks.remove_at(i);

		XrReadbackTensorBufferPICO rb_buf{};
		rb_buf.type = XR_TYPE_READBACK_TENSOR_BUFFER_PICO;
		rb_buf.bufferCapacityInput = 0;
		rb_buf.buffer = nullptr;

		XrCreateBufferFromGlobalTensorCompletionPICO comp{};
		comp.type = XR_TYPE_CREATE_BUFFER_FROM_GLOBAL_TENSOR_COMPLETION_PICO;
		comp.tensorBuffer = &rb_buf;

		res = xrCreateBufferFromGlobalTensorCompletePICO(pr.tensor_handle, pr.future, &comp);
		XrResult code = XR_FAILED(res) ? res : comp.futureResult;
		if (XR_FAILED(code) || rb_buf.bufferCountOutput == 0) {
			_set_error("xrCreateBufferFromGlobalTensorCompletePICO size query failed", code);
			emit_signal("readback_failed", pr.tensor_name, (int)code);
			continue;
		}

		PackedByteArray bytes;
		bytes.resize(rb_buf.bufferCountOutput);
		rb_buf.bufferCapacityInput = rb_buf.bufferCountOutput;
		rb_buf.buffer = bytes.ptrw();

		res = xrCreateBufferFromGlobalTensorCompletePICO(pr.tensor_handle, pr.future, &comp);
		code = XR_FAILED(res) ? res : comp.futureResult;
		if (XR_FAILED(code)) {
			_set_error("xrCreateBufferFromGlobalTensorCompletePICO data read failed", code);
			emit_signal("readback_failed", pr.tensor_name, (int)code);
			continue;
		}

		Dictionary meta;
		const TensorRecord *rec = tensors.getptr(pr.tensor_name);
		if (rec != nullptr) {
			meta["dimensions"] = rec->dimensions;
			meta["channels"] = rec->channels;
			meta["data_type"] = rec->data_type;
		}
		emit_signal("tensor_readback_ready", pr.tensor_name, bytes, meta);
	}
}

bool OpenXRPicoSecureMrExtension::_initialize_secure_mr_functions() {
	GDEXTENSION_INIT_XR_FUNC_V(xrCreateSecureMrFrameworkPICO);
	GDEXTENSION_INIT_XR_FUNC_V(xrDestroySecureMrFrameworkPICO);
	GDEXTENSION_INIT_XR_FUNC_V(xrCreateSecureMrPipelinePICO);
	GDEXTENSION_INIT_XR_FUNC_V(xrDestroySecureMrPipelinePICO);
	GDEXTENSION_INIT_XR_FUNC_V(xrCreateSecureMrOperatorPICO);
	GDEXTENSION_INIT_XR_FUNC_V(xrCreateSecureMrTensorPICO);
	GDEXTENSION_INIT_XR_FUNC_V(xrDestroySecureMrTensorPICO);
	GDEXTENSION_INIT_XR_FUNC_V(xrCreateSecureMrPipelineTensorPICO);
	GDEXTENSION_INIT_XR_FUNC_V(xrSetSecureMrOperatorOperandByNamePICO);
	GDEXTENSION_INIT_XR_FUNC_V(xrSetSecureMrOperatorResultByNamePICO);
	GDEXTENSION_INIT_XR_FUNC_V(xrExecuteSecureMrPipelinePICO);

	if (ext_readback && ext_future) {
		GDEXTENSION_INIT_XR_FUNC_OPT(xrPollFutureEXT);
		GDEXTENSION_INIT_XR_FUNC_OPT(xrCancelFutureEXT);
		GDEXTENSION_INIT_XR_FUNC_OPT(xrCreateBufferFromGlobalTensorAsyncPICO);
		GDEXTENSION_INIT_XR_FUNC_OPT(xrCreateBufferFromGlobalTensorCompletePICO);
		readback_initialized = (xrPollFutureEXT_ptr != nullptr && xrCreateBufferFromGlobalTensorAsyncPICO_ptr != nullptr && xrCreateBufferFromGlobalTensorCompletePICO_ptr != nullptr);
	}

	return true;
}

bool OpenXRPicoSecureMrExtension::is_secure_mr_supported() const {
	return funcs_initialized && ext_secure_mr;
}

bool OpenXRPicoSecureMrExtension::is_readback_supported() const {
	return funcs_initialized && readback_initialized && ext_readback;
}

bool OpenXRPicoSecureMrExtension::is_session_ready() const {
	return session_ready;
}

bool OpenXRPicoSecureMrExtension::is_framework_initialized() const {
	return framework != XR_NULL_HANDLE;
}

bool OpenXRPicoSecureMrExtension::initialize_framework(int p_width, int p_height) {
	if (!is_secure_mr_supported() || !session_ready) {
		_set_error("XR_PICO_secure_mixed_reality not supported or session not ready.");
		return false;
	}
	Ref<OpenXRAPIExtension> api = get_openxr_api();
	if (api.is_null() || !api->is_initialized()) {
		return false;
	}
	XrSession session = (XrSession)api->get_session();
	if (session == XR_NULL_HANDLE) {
		return false;
	}

	shutdown_framework();

	XrSecureMrFrameworkCreateInfoPICO info{};
	info.type = XR_TYPE_SECURE_MR_FRAMEWORK_CREATE_INFO_PICO;
	info.next = nullptr;
	info.width = MAX(32, p_width);
	info.height = MAX(32, p_height);

	XrResult res = xrCreateSecureMrFrameworkPICO(session, &info, &framework);
	if (XR_FAILED(res) || framework == XR_NULL_HANDLE) {
		_set_error("xrCreateSecureMrFrameworkPICO failed", res);
		framework = XR_NULL_HANDLE;
		return false;
	}
	return true;
}

void OpenXRPicoSecureMrExtension::shutdown_framework() {
	_cancel_pending_readbacks();
	_destroy_framework_objects();
}

bool OpenXRPicoSecureMrExtension::_create_tensor_pair(const String &p_name, const PackedInt32Array &p_dims, int p_channels, int p_data_type, int p_usage) {
	if (framework == XR_NULL_HANDLE || model_pipeline == XR_NULL_HANDLE) {
		return false;
	}

	LocalVector<int32_t> dims_buf;
	dims_buf.resize(p_dims.size());
	for (int i = 0; i < p_dims.size(); ++i) {
		dims_buf[i] = p_dims[i];
	}

	XrSecureMrTensorFormatPICO format{};
	format.dataType = (XrSecureMrTensorDataTypePICO)p_data_type;
	format.channel = (int8_t)p_channels;
	format.tensorType = (XrSecureMrTensorTypePICO)p_usage;

	XrSecureMrTensorCreateInfoShapePICO global_info{};
	global_info.type = XR_TYPE_SECURE_MR_TENSOR_CREATE_INFO_SHAPE_PICO;
	global_info.next = nullptr;
	global_info.placeHolder = XR_FALSE;
	global_info.dimensionsCount = (uint32_t)dims_buf.size();
	global_info.dimensions = dims_buf.ptr();
	global_info.format = &format;

	XrSecureMrTensorPICO global_handle = XR_NULL_HANDLE;
	XrResult res = xrCreateSecureMrTensorPICO(framework, reinterpret_cast<XrSecureMrTensorCreateInfoBaseHeaderPICO *>(&global_info), &global_handle);
	if (XR_FAILED(res) || global_handle == XR_NULL_HANDLE) {
		_set_error("xrCreateSecureMrTensorPICO (" + p_name + ") failed", res);
		return false;
	}

	XrSecureMrTensorCreateInfoShapePICO ph_info = global_info;
	ph_info.placeHolder = XR_TRUE;

	XrSecureMrPipelineTensorPICO ph_handle = (XrSecureMrPipelineTensorPICO)0;
	res = xrCreateSecureMrPipelineTensorPICO(model_pipeline, reinterpret_cast<XrSecureMrTensorCreateInfoBaseHeaderPICO *>(&ph_info), &ph_handle);
	if (XR_FAILED(res)) {
		xrDestroySecureMrTensorPICO(global_handle);
		_set_error("xrCreateSecureMrPipelineTensorPICO (" + p_name + ") failed", res);
		return false;
	}

	TensorRecord rec;
	rec.name = p_name;
	rec.global_handle = global_handle;
	rec.placeholder_handle = ph_handle;
	rec.dimensions = p_dims;
	rec.channels = p_channels;
	rec.data_type = p_data_type;
	rec.usage = p_usage;
	tensors[p_name] = rec;
	return true;
}

bool OpenXRPicoSecureMrExtension::create_vst_model_pipeline(
		const PackedByteArray &p_model_bytes,
		const String &p_model_name,
		int p_width,
		int p_height,
		const String &p_input_node_name,
		const Array &p_output_specs,
		bool p_convert_input_to_fp32,
		int p_input_encoding) {
	if (p_model_bytes.is_empty() || p_output_specs.is_empty()) {
		_set_error("Model bytes and output specs must be non-empty.");
		return false;
	}
	if (!initialize_framework(p_width, p_height)) {
		return false;
	}

	XrSecureMrPipelineCreateInfoPICO pipe_info{};
	pipe_info.type = XR_TYPE_SECURE_MR_PIPELINE_CREATE_INFO_PICO;
	pipe_info.next = nullptr;

	XrResult res = xrCreateSecureMrPipelinePICO(framework, &pipe_info, &model_pipeline);
	if (XR_FAILED(res) || model_pipeline == XR_NULL_HANDLE) {
		_set_error("xrCreateSecureMrPipelinePICO failed", res);
		return false;
	}

	// SecureMR image shape convention: {height, width} with 3 RGB channels.
	PackedInt32Array img_dims;
	img_dims.push_back(p_height);
	img_dims.push_back(p_width);

	PackedInt32Array ts_dims;
	ts_dims.push_back(1);

	PackedInt32Array cam_dims;
	cam_dims.push_back(3);
	cam_dims.push_back(3);

	if (!_create_tensor_pair("vst_left_u8", img_dims, 3, TENSOR_UINT8, USAGE_MAT) ||
			!_create_tensor_pair("vst_right_u8", img_dims, 3, TENSOR_UINT8, USAGE_MAT) ||
			!_create_tensor_pair("timestamp", ts_dims, 4, TENSOR_INT32, USAGE_TIMESTAMP) ||
			!_create_tensor_pair("camera_matrix", cam_dims, 1, TENSOR_FLOAT32, USAGE_MAT)) {
		shutdown_framework();
		return false;
	}

	String model_input_tensor_name = "vst_left_u8";
	if (p_convert_input_to_fp32) {
		if (!_create_tensor_pair("vst_left_fp32", img_dims, 3, TENSOR_FLOAT32, USAGE_MAT)) {
			shutdown_framework();
			return false;
		}
		model_input_tensor_name = "vst_left_fp32";
	}

	// Operator 1: RECTIFIED_VST_ACCESS_PICO
	XrSecureMrOperatorPICO vst_op = (XrSecureMrOperatorPICO)0;
	XrSecureMrOperatorCreateInfoPICO vst_op_info{};
	vst_op_info.type = XR_TYPE_SECURE_MR_OPERATOR_CREATE_INFO_PICO;
	vst_op_info.operatorType = XR_SECURE_MR_OPERATOR_TYPE_RECTIFIED_VST_ACCESS_PICO;
	res = xrCreateSecureMrOperatorPICO(model_pipeline, &vst_op_info, &vst_op);
	if (XR_FAILED(res)) {
		_set_error("xrCreateSecureMrOperatorPICO (VST) failed", res);
		shutdown_framework();
		return false;
	}

	xrSetSecureMrOperatorResultByNamePICO(model_pipeline, vst_op, tensors["vst_left_u8"].placeholder_handle, "left image");
	xrSetSecureMrOperatorResultByNamePICO(model_pipeline, vst_op, tensors["vst_right_u8"].placeholder_handle, "right image");
	xrSetSecureMrOperatorResultByNamePICO(model_pipeline, vst_op, tensors["timestamp"].placeholder_handle, "timestamp");
	xrSetSecureMrOperatorResultByNamePICO(model_pipeline, vst_op, tensors["camera_matrix"].placeholder_handle, "camera matrix");

	// Operator 2 (optional): convert UINT8 -> FLOAT32
	if (p_convert_input_to_fp32) {
		XrSecureMrOperatorPICO assign_op = (XrSecureMrOperatorPICO)0;
		XrSecureMrOperatorCreateInfoPICO assign_info{};
		assign_info.type = XR_TYPE_SECURE_MR_OPERATOR_CREATE_INFO_PICO;
		assign_info.operatorType = XR_SECURE_MR_OPERATOR_TYPE_ASSIGNMENT_PICO;
		res = xrCreateSecureMrOperatorPICO(model_pipeline, &assign_info, &assign_op);
		if (XR_FAILED(res)) {
			_set_error("xrCreateSecureMrOperatorPICO (ASSIGNMENT) failed", res);
			shutdown_framework();
			return false;
		}
		xrSetSecureMrOperatorOperandByNamePICO(model_pipeline, assign_op, tensors["vst_left_u8"].placeholder_handle, "src");
		xrSetSecureMrOperatorResultByNamePICO(model_pipeline, assign_op, tensors["vst_left_fp32"].placeholder_handle, "dst");
	}

	// Build output tensors and IO maps for RUN_MODEL_INFERENCE_PICO.
	LocalVector<String> output_tensor_names;
	LocalVector<XrSecureMrOperatorIOMapPICO> output_maps;
	output_maps.resize(p_output_specs.size());

	for (int i = 0; i < p_output_specs.size(); ++i) {
		Dictionary spec = p_output_specs[i];
		String t_name = String(spec.get("name", "out_" + String::num_int64(i)));
		String node_name = String(spec.get("node_name", t_name));
		PackedInt32Array dims = spec.get("dimensions", ts_dims);
		int channels = (int)spec.get("channels", 1);
		int data_type = (int)spec.get("data_type", TENSOR_FLOAT32);
		int usage = (int)spec.get("usage", USAGE_MAT);
		int encoding = (int)spec.get("encoding", MODEL_ENCODING_FLOAT_32);

		if (!_create_tensor_pair(t_name, dims, channels, data_type, usage)) {
			shutdown_framework();
			return false;
		}
		output_tensor_names.push_back(t_name);

		XrSecureMrOperatorIOMapPICO map{};
		map.type = XR_TYPE_SECURE_MR_OPERATOR_IO_MAP_PICO;
		map.encodingType = (XrSecureMrModelEncodingPICO)encoding;
		CharString node_utf8 = node_name.utf8();
		CharString io_utf8 = t_name.utf8();
		std::strncpy(map.nodeName, node_utf8.get_data(), XR_MAX_OPERATOR_NODE_NAME_PICO - 1);
		std::strncpy(map.operatorIOName, io_utf8.get_data(), XR_MAX_OPERATOR_NODE_NAME_PICO - 1);
		output_maps[i] = map;
	}

	XrSecureMrOperatorIOMapPICO input_map{};
	input_map.type = XR_TYPE_SECURE_MR_OPERATOR_IO_MAP_PICO;
	input_map.encodingType = (XrSecureMrModelEncodingPICO)p_input_encoding;
	CharString in_node_utf8 = p_input_node_name.utf8();
	std::strncpy(input_map.nodeName, in_node_utf8.get_data(), XR_MAX_OPERATOR_NODE_NAME_PICO - 1);
	std::strncpy(input_map.operatorIOName, "input_img", XR_MAX_OPERATOR_NODE_NAME_PICO - 1);

	CharString model_name_utf8 = p_model_name.utf8();
	XrSecureMrOperatorModelPICO model_cfg{};
	model_cfg.type = XR_TYPE_SECURE_MR_OPERATOR_MODEL_PICO;
	model_cfg.modelInputCount = 1;
	model_cfg.modelInputs = &input_map;
	model_cfg.modelOutputCount = (uint32_t)output_maps.size();
	model_cfg.modelOutputs = output_maps.ptr();
	model_cfg.bufferSize = (uint32_t)p_model_bytes.size();
	model_cfg.buffer = const_cast<uint8_t *>(p_model_bytes.ptr());
	model_cfg.modelType = XR_SECURE_MR_MODEL_TYPE_QNN_CONTEXT_BINARY_PICO;
	model_cfg.modelName = model_name_utf8.get_data();

	XrSecureMrOperatorCreateInfoPICO model_op_info{};
	model_op_info.type = XR_TYPE_SECURE_MR_OPERATOR_CREATE_INFO_PICO;
	model_op_info.operatorInfo = reinterpret_cast<XrSecureMrOperatorBaseHeaderPICO *>(&model_cfg);
	model_op_info.operatorType = XR_SECURE_MR_OPERATOR_TYPE_RUN_MODEL_INFERENCE_PICO;

	XrSecureMrOperatorPICO model_op = (XrSecureMrOperatorPICO)0;
	res = xrCreateSecureMrOperatorPICO(model_pipeline, &model_op_info, &model_op);
	if (XR_FAILED(res)) {
		_set_error("xrCreateSecureMrOperatorPICO (MODEL) failed", res);
		shutdown_framework();
		return false;
	}

	xrSetSecureMrOperatorOperandByNamePICO(model_pipeline, model_op, tensors[model_input_tensor_name].placeholder_handle, "input_img");
	for (uint32_t i = 0; i < output_tensor_names.size(); ++i) {
		CharString io_utf8 = output_tensor_names[i].utf8();
		xrSetSecureMrOperatorResultByNamePICO(model_pipeline, model_op, tensors[output_tensor_names[i]].placeholder_handle, io_utf8.get_data());
	}

	last_pipeline_run = (XrSecureMrPipelineRunPICO)XR_PIPELINE_RUN_IDLE_PICO;
	return true;
}

bool OpenXRPicoSecureMrExtension::execute_model_pipeline() {
	if (!funcs_initialized || !session_ready || model_pipeline == XR_NULL_HANDLE) {
		return false;
	}

	LocalVector<XrSecureMrPipelineIOPairPICO> pairs;
	for (const KeyValue<String, TensorRecord> &kv : tensors) {
		XrSecureMrPipelineIOPairPICO pair{};
		pair.type = XR_TYPE_SECURE_MR_PIPELINE_IO_PAIR_PICO;
		pair.localPlaceHolderTensor = kv.value.placeholder_handle;
		pair.globalTensor = kv.value.global_handle;
		pairs.push_back(pair);
	}

	XrSecureMrPipelineExecuteParameterPICO param{};
	param.type = XR_TYPE_SECURE_MR_PIPELINE_EXECUTE_PARAMETER_PICO;
	param.pipelineRunToBeWaited = last_pipeline_run;
	param.conditionTensor = XR_NULL_HANDLE;
	param.pairCount = (uint32_t)pairs.size();
	param.pipelineIOPair = pairs.ptr();

	XrSecureMrPipelineRunPICO new_run = (XrSecureMrPipelineRunPICO)XR_PIPELINE_RUN_IDLE_PICO;
	XrResult res = xrExecuteSecureMrPipelinePICO(model_pipeline, &param, &new_run);
	if (XR_FAILED(res)) {
		_set_error("xrExecuteSecureMrPipelinePICO failed", res);
		return false;
	}
	last_pipeline_run = new_run;
	executions_count += 1;
	return true;
}

bool OpenXRPicoSecureMrExtension::request_tensor_readback(const String &p_tensor_name) {
	if (!is_readback_supported() || !session_ready) {
		_set_error("XR_PICO_readback_tensor unavailable or session not ready.");
		return false;
	}
	const TensorRecord *rec = tensors.getptr(p_tensor_name);
	if (rec == nullptr || rec->global_handle == XR_NULL_HANDLE) {
		_set_error("Unknown SecureMR global tensor: " + p_tensor_name);
		return false;
	}

	XrFutureEXT future = XR_NULL_FUTURE_EXT;
	XrResult res = xrCreateBufferFromGlobalTensorAsyncPICO(rec->global_handle, &future);
	if (XR_FAILED(res) || future == XR_NULL_FUTURE_EXT) {
		String msg = "xrCreateBufferFromGlobalTensorAsyncPICO failed";
		if (res == XR_ERROR_PERMISSION_INSUFFICIENT) {
			msg = "Missing android.permission.CAMERA for SecureMR tensor readback";
		}
		_set_error(msg, res);
		return false;
	}

	pending_readbacks.push_back({ future, p_tensor_name, rec->global_handle });
	return true;
}

String OpenXRPicoSecureMrExtension::get_last_error() const {
	return last_error;
}

Dictionary OpenXRPicoSecureMrExtension::get_diagnostics() const {
	Dictionary d;
	d["ext_future"] = ext_future;
	d["ext_secure_mr"] = ext_secure_mr;
	d["ext_readback"] = ext_readback;
	d["funcs_initialized"] = funcs_initialized;
	d["readback_initialized"] = readback_initialized;
	d["session_ready"] = session_ready;
	d["framework_initialized"] = framework != XR_NULL_HANDLE;
	d["pipeline_ready"] = model_pipeline != XR_NULL_HANDLE;
	d["tensors_count"] = (int)tensors.size();
	d["executions_count"] = executions_count;
	d["last_error"] = last_error;
	return d;
}

void OpenXRPicoSecureMrExtension::_cancel_pending_readbacks() {
	Ref<OpenXRAPIExtension> api = get_openxr_api();
	if (funcs_initialized && xrCancelFutureEXT_ptr && api.is_valid() && api->is_initialized()) {
		XrInstance instance = (XrInstance)api->get_instance();
		if (instance != XR_NULL_HANDLE) {
			for (uint32_t i = 0; i < pending_readbacks.size(); ++i) {
				XrFutureCancelInfoEXT cancel_info{};
				cancel_info.type = XR_TYPE_FUTURE_CANCEL_INFO_EXT;
				cancel_info.future = pending_readbacks[i].future;
				xrCancelFutureEXT(instance, &cancel_info);
			}
		}
	}
	pending_readbacks.clear();
}

void OpenXRPicoSecureMrExtension::_destroy_framework_objects() {
	if (funcs_initialized) {
		if (model_pipeline != XR_NULL_HANDLE) {
			xrDestroySecureMrPipelinePICO(model_pipeline);
		}
		for (const KeyValue<String, TensorRecord> &kv : tensors) {
			if (kv.value.global_handle != XR_NULL_HANDLE) {
				xrDestroySecureMrTensorPICO(kv.value.global_handle);
			}
		}
		if (framework != XR_NULL_HANDLE) {
			xrDestroySecureMrFrameworkPICO(framework);
		}
	}
	tensors.clear();
	model_pipeline = XR_NULL_HANDLE;
	framework = XR_NULL_HANDLE;
	last_pipeline_run = (XrSecureMrPipelineRunPICO)XR_PIPELINE_RUN_IDLE_PICO;
}

void OpenXRPicoSecureMrExtension::_set_error(const String &p_msg, XrResult p_result) {
	if (p_result != XR_SUCCESS && get_openxr_api().is_valid()) {
		last_error = p_msg + String(" (") + get_openxr_api()->get_error_string((int64_t)p_result) + String(")");
	} else {
		last_error = p_msg;
	}
	UtilityFunctions::printerr("[pico_openxr_securemr] ", last_error);
}
