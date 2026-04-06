/*
 * SvdFusedLinear Kernel - Cube Matmul API Optimized
 *
 * y = B * (A * x)
 *
 * Step 1: t = A * x   (intermediate in GM workspace)
 * Step 2: y = B * t
 *
 * Uses AscendC Matmul API (Cube Unit) instead of scalar loops
 *
 * Input:  x [dIn, batch], mat_a [rank, dIn], mat_b [dOut, rank]
 * Output: y [dOut, batch]
 */

#include "kernel_operator.h"
#include "lib/matmul_intf.h"

using namespace AscendC;
using namespace matmul;

using AType = MatmulType<TPosition::GM, CubeFormat::ND, half>;
using BType = MatmulType<TPosition::GM, CubeFormat::ND, half>;
using CType = MatmulType<TPosition::GM, CubeFormat::ND, half>;

class KernelSvdFusedLinear {
public:
    __aicore__ inline KernelSvdFusedLinear() {}

    __aicore__ inline void Init(GM_ADDR x, GM_ADDR mat_a, GM_ADDR mat_b, GM_ADDR y,
                                GM_ADDR workspace,
                                uint32_t dIn, uint32_t dOut, uint32_t rank, uint32_t batch) {
        this->dIn = dIn;
        this->dOut = dOut;
        this->rank = rank;
        this->batch = batch;

        xGm.SetGlobalBuffer((__gm__ half *)x, dIn * batch);
        matAGm.SetGlobalBuffer((__gm__ half *)mat_a, rank * dIn);
        matBGm.SetGlobalBuffer((__gm__ half *)mat_b, dOut * rank);
        yGm.SetGlobalBuffer((__gm__ half *)y, dOut * batch);
        // Use GetUserWorkspace to skip past the 16MB system-reserved region
        tGm.SetGlobalBuffer((__gm__ half *)GetUserWorkspace(workspace), rank * batch);
    }

    __aicore__ inline void Process() {
        // mm1: t[rank, batch] = A[rank, dIn] * x[dIn, batch]
        mm1.SetOrgShape(rank, batch, dIn);
        mm1.SetSingleShape(rank, batch, dIn);
        mm1.SetTensorA(matAGm, false);
        mm1.SetTensorB(xGm, false);
        mm1.IterateAll(tGm, false);
        mm1.End();

        // mm2: y[dOut, batch] = B[dOut, rank] * t[rank, batch]
        mm2.SetOrgShape(dOut, batch, rank);
        mm2.SetSingleShape(dOut, batch, rank);
        mm2.SetTensorA(matBGm, false);
        mm2.SetTensorB(tGm, false);
        mm2.IterateAll(yGm, false);
        mm2.End();
    }

public:
    TPipe pipe;
    Matmul<AType, BType, CType> mm1;
    Matmul<AType, BType, CType> mm2;

private:
    GlobalTensor<half> xGm;
    GlobalTensor<half> matAGm;
    GlobalTensor<half> matBGm;
    GlobalTensor<half> yGm;
    GlobalTensor<half> tGm;
    uint32_t dIn;
    uint32_t dOut;
    uint32_t rank;
    uint32_t batch;
};

extern "C" __global__ __aicore__ void svd_fused_linear(
    GM_ADDR x, GM_ADDR mat_a, GM_ADDR mat_b, GM_ADDR y,
    GM_ADDR workspace, GM_ADDR tiling) {
    GET_TILING_DATA(tilingData, tiling);
    const TCubeTiling* __restrict mm1Tiling = &(tilingData.cubeTiling1);
    const TCubeTiling* __restrict mm2Tiling = &(tilingData.cubeTiling2);

    KernelSvdFusedLinear op;
    REGIST_MATMUL_OBJ(&op.pipe, GetSysWorkSpacePtr(), op.mm1, mm1Tiling, op.mm2, mm2Tiling);
    op.Init(x, mat_a, mat_b, y, workspace,
            tilingData.dIn, tilingData.dOut, tilingData.rank, tilingData.batch);
    op.Process();
}
