#include "svd_fused_linear_tiling.h"
#include "register/op_def_registry.h"
#include "tiling/platform/platform_ascendc.h"

namespace optiling {
static ge::graphStatus TilingFunc(gert::TilingContext* context)
{
    SvdFusedLinearTilingData tiling;

    // x: [dIn, batch], mat_a: [rank, dIn], mat_b: [dOut, rank]
    const gert::StorageShape* x_shape = context->GetInputShape(0);
    const gert::StorageShape* a_shape = context->GetInputShape(1);
    const gert::StorageShape* b_shape = context->GetInputShape(2);

    uint32_t dIn   = x_shape->GetStorageShape().GetDim(0);
    uint32_t batch = x_shape->GetStorageShape().GetDim(1);
    uint32_t rank  = a_shape->GetStorageShape().GetDim(0);
    uint32_t dOut  = b_shape->GetStorageShape().GetDim(0);

    tiling.set_dIn(dIn);
    tiling.set_dOut(dOut);
    tiling.set_rank(rank);
    tiling.set_batch(batch);

    auto ascendcPlatform = platform_ascendc::PlatformAscendC(context->GetPlatformInfo());

    // mm1 tiling: t = A * x, A[rank, dIn] * x[dIn, batch] => t[rank, batch]
    {
        matmul_tiling::MatmulApiTiling tilingApi(ascendcPlatform);
        tilingApi.SetAType(matmul_tiling::TPosition::GM,
                           matmul_tiling::CubeFormat::ND,
                           matmul_tiling::DataType::DT_FLOAT16, false);
        tilingApi.SetBType(matmul_tiling::TPosition::GM,
                           matmul_tiling::CubeFormat::ND,
                           matmul_tiling::DataType::DT_FLOAT16, false);
        tilingApi.SetCType(matmul_tiling::TPosition::GM,
                           matmul_tiling::CubeFormat::ND,
                           matmul_tiling::DataType::DT_FLOAT16);
        tilingApi.SetShape(rank, batch, dIn);
        tilingApi.SetOrgShape(rank, batch, dIn);
        tilingApi.SetBufferSpace(-1, -1, -1);
        tilingApi.GetTiling(tiling.cubeTiling1);
    }

    // mm2 tiling: y = B * t, B[dOut, rank] * t[rank, batch] => y[dOut, batch]
    {
        matmul_tiling::MatmulApiTiling tilingApi(ascendcPlatform);
        tilingApi.SetAType(matmul_tiling::TPosition::GM,
                           matmul_tiling::CubeFormat::ND,
                           matmul_tiling::DataType::DT_FLOAT16, false);
        tilingApi.SetBType(matmul_tiling::TPosition::GM,
                           matmul_tiling::CubeFormat::ND,
                           matmul_tiling::DataType::DT_FLOAT16, false);
        tilingApi.SetCType(matmul_tiling::TPosition::GM,
                           matmul_tiling::CubeFormat::ND,
                           matmul_tiling::DataType::DT_FLOAT16);
        tilingApi.SetShape(dOut, batch, rank);
        tilingApi.SetOrgShape(dOut, batch, rank);
        tilingApi.SetBufferSpace(-1, -1, -1);
        tilingApi.GetTiling(tiling.cubeTiling2);
    }

    context->SetBlockDim(1);

    // Workspace: 16MB system reserved (for Matmul API) + user data (intermediate tensor t)
    size_t sysWsSize = 16 * 1024 * 1024;  // RESERVED_WORKSPACE for 910B
    size_t userWsSize = ((size_t)rank * batch * sizeof(uint16_t) + 31) / 32 * 32;
    size_t *ws = context->GetWorkspaceSizes(1);
    ws[0] = sysWsSize + userWsSize;

    tiling.SaveToBuffer(context->GetRawTilingData()->GetData(),
                        context->GetRawTilingData()->GetCapacity());
    context->GetRawTilingData()->SetDataSize(tiling.GetDataSize());

    return ge::GRAPH_SUCCESS;
}
}

namespace ge {
static ge::graphStatus InferShape(gert::InferShapeContext* context)
{
    // x: [dIn, batch], mat_b: [dOut, rank] => y: [dOut, batch]
    const gert::Shape* x_shape = context->GetInputShape(0);
    const gert::Shape* b_shape = context->GetInputShape(2);
    gert::Shape* y_shape = context->GetOutputShape(0);

    y_shape->SetDimNum(2);
    y_shape->SetDim(0, b_shape->GetDim(0));  // dOut
    y_shape->SetDim(1, x_shape->GetDim(1));  // batch
    return GRAPH_SUCCESS;
}

static ge::graphStatus InferDataType(gert::InferDataTypeContext *context)
{
    const auto inputDataType = context->GetInputDataType(0);
    context->SetOutputDataType(0, inputDataType);
    return ge::GRAPH_SUCCESS;
}
}

namespace ops {
class SvdFusedLinear : public OpDef {
public:
    explicit SvdFusedLinear(const char* name) : OpDef(name)
    {
        this->Input("x")
            .ParamType(REQUIRED)
            .DataType({ge::DT_FLOAT16})
            .Format({ge::FORMAT_ND})
            .UnknownShapeFormat({ge::FORMAT_ND});
        this->Input("mat_a")
            .ParamType(REQUIRED)
            .DataType({ge::DT_FLOAT16})
            .Format({ge::FORMAT_ND})
            .UnknownShapeFormat({ge::FORMAT_ND});
        this->Input("mat_b")
            .ParamType(REQUIRED)
            .DataType({ge::DT_FLOAT16})
            .Format({ge::FORMAT_ND})
            .UnknownShapeFormat({ge::FORMAT_ND});
        this->Output("y")
            .ParamType(REQUIRED)
            .DataType({ge::DT_FLOAT16})
            .Format({ge::FORMAT_ND})
            .UnknownShapeFormat({ge::FORMAT_ND});

        this->SetInferShape(ge::InferShape).SetInferDataType(ge::InferDataType);

        this->AICore()
            .SetTiling(optiling::TilingFunc);
        this->AICore().AddConfig("ascend910b");
    }
};

OP_ADD(SvdFusedLinear);
}
