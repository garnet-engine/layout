#include <yoga/Yoga.h>

// Trampoline avoiding C struct-by-value returns across the Crystal FFI boundary
// (which hits LLVM sret codegen bugs on wasm32-unknown-wasi).
typedef void (*GarnetYogaMeasureFunc)(
    YGNodeConstRef node,
    float width,
    int widthMode,
    float height,
    int heightMode,
    float* outWidth,
    float* outHeight);

static GarnetYogaMeasureFunc g_garnet_yoga_measure_cb = nullptr;

static YGSize garnet_yoga_measure_trampoline(
    YGNodeConstRef node,
    float width,
    YGMeasureMode widthMode,
    float height,
    YGMeasureMode heightMode) {
  YGSize out = {0.0f, 0.0f};
  if (g_garnet_yoga_measure_cb != nullptr) {
    g_garnet_yoga_measure_cb(
        node,
        width,
        static_cast<int>(widthMode),
        height,
        static_cast<int>(heightMode),
        &out.width,
        &out.height);
  }
  return out;
}

extern "C" {

void garnet_yoga_set_measure_handler(GarnetYogaMeasureFunc cb) {
  g_garnet_yoga_measure_cb = cb;
}

void garnet_yoga_set_measured(YGNodeRef node, int enabled) {
  YGNodeSetMeasureFunc(node, enabled ? garnet_yoga_measure_trampoline : nullptr);
}

}
