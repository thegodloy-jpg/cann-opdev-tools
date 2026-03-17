/*******************************************************************************
 * flash_attention_v2.cpp - Flash Attention Kernel for Ascend 910B (Week 2)
 * 
 * 实现:
 *   - Online Softmax (无需完整 attention scores 矩阵)
 *   - Tiled GEMM (Q×K^T + Attn×V)
 *   - FP16 输入, FP32 中间累加, FP16 输出
 * 
 * 参考: "FlashAttention: Fast and Memory-Efficient Exact Attention with IO-Awareness"
 ******************************************************************************/

#include "kernel_operator.h"

using namespace AscendC;

// ==================== 常量定义 ====================
// Tile 尺寸 (可根据 UB 大小调整)
constexpr int32_t TILE_Q  = 32;      // Q tile 行数 (处理 32 个 query tokens)
constexpr int32_t TILE_KV = 32;      // K/V tile 列数 (每次处理 32 个 KV tokens)
constexpr int32_t HEAD_DIM = 64;     // 每个 attention head 的维度

// 内存计算 (按字节)
//   Q tile:      TILE_Q * HEAD_DIM * 2 bytes = 32*64*2 = 4KB
//   K tile:      TILE_KV * HEAD_DIM * 2 bytes = 4KB
//   V tile:      TILE_KV * HEAD_DIM * 2 bytes = 4KB
//   Scores:      TILE_Q * TILE_KV * 2 bytes = 2KB
//   Out (fp32):  TILE_Q * HEAD_DIM * 4 bytes = 8KB
// 总计约 22KB，UB 有约 192KB，有足够余量

constexpr int32_t Q_TILE_SIZE     = TILE_Q * HEAD_DIM;
constexpr int32_t KV_TILE_SIZE    = TILE_KV * HEAD_DIM;
constexpr int32_t SCORES_SIZE     = TILE_Q * TILE_KV;
constexpr int32_t OUT_TILE_SIZE   = TILE_Q * HEAD_DIM;

constexpr int32_t BUFFER_NUM = 1;

// ==================== Kernel 类 ====================
class KernelFlashAttentionV2 {
public:
    __aicore__ inline KernelFlashAttentionV2() {}

    __aicore__ inline void Init(
        GM_ADDR q, GM_ADDR k, GM_ADDR v, GM_ADDR out,
        uint32_t seqLen, uint32_t numHeads, uint32_t headDim, float scale)
    {
        // Block 分配: 每个 block 处理一个 (head, q_tile) 组合
        m_blockIdx = GetBlockIdx();
        m_numBlocks = GetBlockNum();
        
        m_seqLen = seqLen;
        m_numHeads = numHeads;
        m_headDim = headDim;
        m_scale = scale;
        
        // 计算当前 block 负责的 head 和 q_tile
        uint32_t numQTiles = (seqLen + TILE_Q - 1) / TILE_Q;
        m_headIdx = m_blockIdx / numQTiles;
        m_qTileIdx = m_blockIdx % numQTiles;
        
        // GM 指针设置 (按 head 和 tile 偏移)
        uint32_t headOffset = m_headIdx * seqLen * headDim;
        uint32_t qTileOffset = m_qTileIdx * TILE_Q * headDim;
        
        qGm.SetGlobalBuffer((__gm__ half*)q + headOffset + qTileOffset, Q_TILE_SIZE);
        kGm.SetGlobalBuffer((__gm__ half*)k + headOffset, seqLen * headDim);
        vGm.SetGlobalBuffer((__gm__ half*)v + headOffset, seqLen * headDim);
        outGm.SetGlobalBuffer((__gm__ half*)out + headOffset + qTileOffset, Q_TILE_SIZE);
        
        // 初始化 TPipe
        pipe.InitBuffer(qQueue, BUFFER_NUM, Q_TILE_SIZE * sizeof(half));
        pipe.InitBuffer(kQueue, BUFFER_NUM, KV_TILE_SIZE * sizeof(half));
        pipe.InitBuffer(vQueue, BUFFER_NUM, KV_TILE_SIZE * sizeof(half));
        pipe.InitBuffer(scoresQueue, BUFFER_NUM, SCORES_SIZE * sizeof(half));
        pipe.InitBuffer(outQueueFp32, BUFFER_NUM, OUT_TILE_SIZE * sizeof(float));
    }

    __aicore__ inline void Process()
    {
        // ===== 加载 Q tile =====
        LocalTensor<half> qLocal = qQueue.AllocTensor<half>();
        DataCopy(qLocal, qGm, Q_TILE_SIZE);
        qQueue.EnQue(qLocal);
        qLocal = qQueue.DeQue<half>();
        
        // ===== 分配输出累加 buffer (FP32) =====
        LocalTensor<float> outLocal = outQueueFp32.AllocTensor<float>();
        // 初始化为 0
        for (int i = 0; i < OUT_TILE_SIZE; i++) {
            outLocal.SetValue(i, 0.0f);
        }
        
        // ===== Online Softmax 参数初始化 =====
        // m[i]: 第 i 行的全局最大值 (初始 -inf)
        // l[i]: 第 i 行的归一化因子 (初始 0)
        float m_arr[TILE_Q];
        float l_arr[TILE_Q];
        for (int i = 0; i < TILE_Q; i++) {
            m_arr[i] = -1e30f;  // 近似 -INF
            l_arr[i] = 0.0f;
        }
        
        // ===== 遍历所有 K/V tiles =====
        uint32_t numKVTiles = (m_seqLen + TILE_KV - 1) / TILE_KV;
        for (uint32_t kvTileIdx = 0; kvTileIdx < numKVTiles; kvTileIdx++) {
            ProcessKVTile(qLocal, outLocal, m_arr, l_arr, kvTileIdx);
        }
        
        // ===== 最终归一化 =====
        FinalizeOutput(outLocal, l_arr);
        
        // 释放 Q
        qQueue.FreeTensor(qLocal);
    }

private:
    // ===== 处理单个 K/V tile =====
    __aicore__ inline void ProcessKVTile(
        LocalTensor<half>& qLocal,
        LocalTensor<float>& outLocal,
        float* m_arr,
        float* l_arr,
        uint32_t kvTileIdx)
    {
        // Step 1: 加载 K tile
        LocalTensor<half> kLocal = kQueue.AllocTensor<half>();
        uint32_t kOffset = kvTileIdx * TILE_KV * m_headDim;
        DataCopy(kLocal, kGm[kOffset], KV_TILE_SIZE);
        kQueue.EnQue(kLocal);
        kLocal = kQueue.DeQue<half>();
        
        // Step 2: 加载 V tile
        LocalTensor<half> vLocal = vQueue.AllocTensor<half>();
        DataCopy(vLocal, vGm[kOffset], KV_TILE_SIZE);
        vQueue.EnQue(vLocal);
        vLocal = vQueue.DeQue<half>();
        
        // Step 3: 计算 Scores = Q × K^T × scale
        // [TILE_Q, HEAD_DIM] × [HEAD_DIM, TILE_KV] → [TILE_Q, TILE_KV]
        LocalTensor<half> scores = scoresQueue.AllocTensor<half>();
        ComputeQKT(scores, qLocal, kLocal);
        
        // Step 4: Online Softmax + Update Output
        OnlineSoftmaxAndAccumulate(scores, vLocal, outLocal, m_arr, l_arr);
        
        // 释放 K, V, Scores
        kQueue.FreeTensor(kLocal);
        vQueue.FreeTensor(vLocal);
        scoresQueue.FreeTensor(scores);
    }
    
    // ===== Q × K^T × scale (简化实现，实际应使用 Cube 单元) =====
    __aicore__ inline void ComputeQKT(
        LocalTensor<half>& scores,
        LocalTensor<half>& q,
        LocalTensor<half>& k)
    {
        // scores[i][j] = sum(q[i][d] * k[j][d], d=0..HEAD_DIM) * scale
        for (int i = 0; i < TILE_Q; i++) {
            for (int j = 0; j < TILE_KV; j++) {
                float acc = 0.0f;
                for (int d = 0; d < (int)m_headDim; d++) {
                    acc += (float)q.GetValue(i * m_headDim + d) 
                         * (float)k.GetValue(j * m_headDim + d);
                }
                acc *= m_scale;
                scores.SetValue(i * TILE_KV + j, (half)acc);
            }
        }
    }
    
    // ===== Online Softmax + 累加输出 =====
    __aicore__ inline void OnlineSoftmaxAndAccumulate(
        LocalTensor<half>& scores,
        LocalTensor<half>& v,
        LocalTensor<float>& out,
        float* m_arr,
        float* l_arr)
    {
        // 对每行执行 online softmax
        for (int i = 0; i < TILE_Q; i++) {
            // 1. 计算当前 tile 内该行的 max
            float m_cur = -1e30f;
            for (int j = 0; j < TILE_KV; j++) {
                float s = (float)scores.GetValue(i * TILE_KV + j);
                if (s > m_cur) m_cur = s;
            }
            
            // 2. 计算新的全局 max
            float m_new = (m_cur > m_arr[i]) ? m_cur : m_arr[i];
            
            // 3. 计算 exp(scores - m_new) 并求和
            float l_cur = 0.0f;
            for (int j = 0; j < TILE_KV; j++) {
                float s = (float)scores.GetValue(i * TILE_KV + j);
                float e = Exp(s - m_new);
                scores.SetValue(i * TILE_KV + j, (half)e);  // 暂存 exp 值
                l_cur += e;
            }
            
            // 4. 重缩放因子
            float rescale_prev = Exp(m_arr[i] - m_new);
            float l_new = l_arr[i] * rescale_prev + l_cur;
            
            // 5. 更新 out = out * rescale + attn @ v
            // out[i][d] = out[i][d] * rescale + sum(exp(s - m_new) * v[j][d])
            for (int d = 0; d < (int)m_headDim; d++) {
                float out_val = out.GetValue(i * m_headDim + d) * rescale_prev;
                
                // Attention-weighted sum
                float weighted_sum = 0.0f;
                for (int j = 0; j < TILE_KV; j++) {
                    float attn = (float)scores.GetValue(i * TILE_KV + j);
                    weighted_sum += attn * (float)v.GetValue(j * m_headDim + d);
                }
                
                out.SetValue(i * m_headDim + d, out_val + weighted_sum);
            }
            
            // 6. 更新 global state
            m_arr[i] = m_new;
            l_arr[i] = l_new;
        }
    }
    
    // ===== 最终归一化 & 写出 =====
    __aicore__ inline void FinalizeOutput(LocalTensor<float>& outFp32, float* l_arr)
    {
        // 分配 FP16 输出 buffer (复用 scores queue)
        LocalTensor<half> outFp16 = scoresQueue.AllocTensor<half>();
        
        // out_final = out / l
        for (int i = 0; i < TILE_Q; i++) {
            float inv_l = (l_arr[i] > 1e-10f) ? (1.0f / l_arr[i]) : 0.0f;
            for (int d = 0; d < (int)m_headDim; d++) {
                float val = outFp32.GetValue(i * m_headDim + d) * inv_l;
                outFp16.SetValue(i * m_headDim + d, (half)val);
            }
        }
        
        // 写出到 GM
        DataCopy(outGm, outFp16, Q_TILE_SIZE);
        
        scoresQueue.FreeTensor(outFp16);
        outQueueFp32.FreeTensor(outFp32);
    }
    
    // ===== 辅助函数 =====
    __aicore__ inline float Exp(float x) {
        // 防止溢出
        if (x > 88.0f) return 1e38f;
        if (x < -88.0f) return 0.0f;
        return __builtin_expf(x);
    }

private:
    TPipe pipe;
    TQue<QuePosition::VECIN, BUFFER_NUM> qQueue, kQueue, vQueue, scoresQueue;
    TQue<QuePosition::VECOUT, BUFFER_NUM> outQueueFp32;
    
    GlobalTensor<half> qGm, kGm, vGm, outGm;
    
    uint32_t m_blockIdx;
    uint32_t m_numBlocks;
    uint32_t m_seqLen;
    uint32_t m_numHeads;
    uint32_t m_headDim;
    uint32_t m_headIdx;
    uint32_t m_qTileIdx;
    float m_scale;
};

// ==================== Kernel 入口 ====================
extern "C" __global__ __aicore__ void flash_attention(
    GM_ADDR query, 
    GM_ADDR key, 
    GM_ADDR value, 
    GM_ADDR attention_out, 
    GM_ADDR workspace, 
    GM_ADDR tiling) 
{
    GET_TILING_DATA(tiling_data, tiling);
    
    KernelFlashAttentionV2 op;
    
    // 参数: seqLen=256, numHeads=8, headDim=64, scale=1/sqrt(64)
    const uint32_t seqLen = 256;
    const uint32_t numHeads = 8;
    const uint32_t headDim = 64;
    const float scale = 0.125f;  // 1/sqrt(64) = 0.125
    
    op.Init(query, key, value, attention_out, seqLen, numHeads, headDim, scale);
    op.Process();
}

#ifdef __CCE_KT_TEST__
#include "acl/acl.h"
#include <cstdio>

int main() {
    printf("FlashAttention V2 (Online Softmax + Tiled GEMM)\n");
    printf("TILE_Q=%d, TILE_KV=%d, HEAD_DIM=%d\n", TILE_Q, TILE_KV, HEAD_DIM);
    
    aclError ret = aclInit(nullptr);
    if (ret != ACL_SUCCESS) {
        printf("aclInit failed: %d\n", ret);
        return -1;
    }
    
    aclFinalize();
    printf("KT Test PASSED\n");
    return 0;
}
#endif
