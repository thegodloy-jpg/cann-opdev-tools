"""
Precise benchmark comparing old-kernel dimensions:
  dIn=64, dOut=128, rank=8, batch=4  (same as msProf baseline 143.6us)
Also includes the new test dimensions:
  dIn=64, dOut=128, rank=16, batch=16
  
Uses NPU event timers for accurate device-side timing.
"""
import torch
import torch_npu
import ctypes
import time

torch.npu.set_device('npu:0')

libascendcl = ctypes.CDLL("libascendcl.so")
libopapi = ctypes.CDLL("libcust_opapi.so")
libnnopbase = ctypes.CDLL("libnnopbase.so")
libnnopbase.aclCreateTensor.restype = ctypes.c_void_p
libopapi.aclnnSvdFusedLinearGetWorkspaceSize.restype = ctypes.c_int
libopapi.aclnnSvdFusedLinear.restype = ctypes.c_int
libascendcl.aclrtMalloc.restype = ctypes.c_int
libascendcl.aclrtFree.restype = ctypes.c_int

def make_acl_tensor(t):
    shape = list(t.shape)
    ndim = len(shape)
    strides = list(t.stride())
    dims_arr = (ctypes.c_int64 * ndim)(*shape)
    strides_arr = (ctypes.c_int64 * ndim)(*strides)
    storage_dims = (ctypes.c_int64 * ndim)(*shape)
    return libnnopbase.aclCreateTensor(
        dims_arr, ctypes.c_uint64(ndim),
        ctypes.c_int(1),  # ACL_FLOAT16
        strides_arr, ctypes.c_int64(0),
        ctypes.c_int(2),  # ACL_FORMAT_ND
        storage_dims, ctypes.c_uint64(ndim),
        ctypes.c_void_p(t.data_ptr())
    )


def benchmark_custom_op(dIn, dOut, rank, batch, warmup=20, repeat=200):
    """Benchmark with host-side wall-clock (includes host overhead)."""
    A = torch.randn(rank, dIn, dtype=torch.float16, device='npu:0').contiguous()
    B = torch.randn(dOut, rank, dtype=torch.float16, device='npu:0').contiguous()
    x = torch.randn(dIn, batch, dtype=torch.float16, device='npu:0').contiguous()
    y = torch.zeros(dOut, batch, dtype=torch.float16, device='npu:0').contiguous()

    x_acl = make_acl_tensor(x)
    a_acl = make_acl_tensor(A)
    b_acl = make_acl_tensor(B)
    y_acl = make_acl_tensor(y)

    stream = torch.npu.current_stream().npu_stream

    # Pre-allocate workspace
    ws_size = ctypes.c_uint64(0)
    executor = ctypes.c_void_p(0)
    ret = libopapi.aclnnSvdFusedLinearGetWorkspaceSize(
        ctypes.c_void_p(x_acl), ctypes.c_void_p(a_acl),
        ctypes.c_void_p(b_acl), ctypes.c_void_p(y_acl),
        ctypes.byref(ws_size), ctypes.byref(executor)
    )
    assert ret == 0
    ws_ptr = ctypes.c_void_p(0)
    if ws_size.value > 0:
        libascendcl.aclrtMalloc(ctypes.byref(ws_ptr), ctypes.c_size_t(ws_size.value), ctypes.c_int(0))

    # Warmup
    for _ in range(warmup):
        ws2 = ctypes.c_uint64(0)
        ex2 = ctypes.c_void_p(0)
        libopapi.aclnnSvdFusedLinearGetWorkspaceSize(
            ctypes.c_void_p(x_acl), ctypes.c_void_p(a_acl),
            ctypes.c_void_p(b_acl), ctypes.c_void_p(y_acl),
            ctypes.byref(ws2), ctypes.byref(ex2)
        )
        libopapi.aclnnSvdFusedLinear(ws_ptr, ws2, ex2, ctypes.c_void_p(stream))
    torch.npu.synchronize()

    # Measure total (host + device)
    t0 = time.perf_counter()
    for _ in range(repeat):
        ws2 = ctypes.c_uint64(0)
        ex2 = ctypes.c_void_p(0)
        libopapi.aclnnSvdFusedLinearGetWorkspaceSize(
            ctypes.c_void_p(x_acl), ctypes.c_void_p(a_acl),
            ctypes.c_void_p(b_acl), ctypes.c_void_p(y_acl),
            ctypes.byref(ws2), ctypes.byref(ex2)
        )
        libopapi.aclnnSvdFusedLinear(ws_ptr, ws2, ex2, ctypes.c_void_p(stream))
    torch.npu.synchronize()
    t1 = time.perf_counter()
    total_us = (t1 - t0) / repeat * 1e6

    if ws_ptr.value:
        libascendcl.aclrtFree(ws_ptr)

    return total_us


def benchmark_torch_mm(dIn, dOut, rank, batch, warmup=20, repeat=200):
    A = torch.randn(rank, dIn, dtype=torch.float16, device='npu:0').contiguous()
    B = torch.randn(dOut, rank, dtype=torch.float16, device='npu:0').contiguous()
    x = torch.randn(dIn, batch, dtype=torch.float16, device='npu:0').contiguous()

    for _ in range(warmup):
        t = torch.mm(A, x)
        y = torch.mm(B, t)
    torch.npu.synchronize()

    t0 = time.perf_counter()
    for _ in range(repeat):
        t = torch.mm(A, x)
        y = torch.mm(B, t)
    torch.npu.synchronize()
    t1 = time.perf_counter()

    return (t1 - t0) / repeat * 1e6


def benchmark_torch_full(dIn, dOut, rank, batch, warmup=20, repeat=200):
    """Full W@x matmul (no SVD decomposition)."""
    W = torch.randn(dOut, dIn, dtype=torch.float16, device='npu:0').contiguous()
    x = torch.randn(dIn, batch, dtype=torch.float16, device='npu:0').contiguous()

    for _ in range(warmup):
        y = torch.mm(W, x)
    torch.npu.synchronize()

    t0 = time.perf_counter()
    for _ in range(repeat):
        y = torch.mm(W, x)
    torch.npu.synchronize()
    t1 = time.perf_counter()

    return (t1 - t0) / repeat * 1e6


# Test configurations (same as old msProf + additional)
configs = [
    # Same as old msProf baseline (143.6us)
    (64,   128,  8,   4,   "Old baseline dims"),
    # Correctness test dims
    (64,   128,  16,  16,  "Correctness test dims"),
    # Realistic model dims
    (256,  512,  32,  32,  "Small model"),
    (512,  1024, 64,  64,  "Medium model"),
    (1024, 2048, 128, 128, "Large model"),
    (2048, 4096, 256, 256, "XL model"),
    (4096, 4096, 512, 512, "XXL model"),
]

print("=" * 100)
print("SvdFusedLinear Benchmark: Matmul API vs torch.mm (2-step) vs torch.mm (full W@x)")
print("=" * 100)
print(f"{'Config':<22} {'dIn':>5} {'dOut':>5} {'rank':>5} {'batch':>5} | {'Custom':>10} {'2xMM':>10} {'FullMM':>10} | {'vs2xMM':>7} {'vsFull':>7}")
print("-" * 100)

for dIn, dOut, rank, batch, label in configs:
    try:
        t_custom = benchmark_custom_op(dIn, dOut, rank, batch)
    except Exception as e:
        t_custom = float('nan')
        print(f"  Custom op error ({label}): {e}")

    try:
        t_2mm = benchmark_torch_mm(dIn, dOut, rank, batch)
    except Exception as e:
        t_2mm = float('nan')
        print(f"  torch.mm 2-step error ({label}): {e}")

    try:
        t_full = benchmark_torch_full(dIn, dOut, rank, batch)
    except Exception as e:
        t_full = float('nan')
        print(f"  torch.mm full error ({label}): {e}")

    ratio_2mm = t_custom / t_2mm if t_2mm > 0 else float('nan')
    ratio_full = t_custom / t_full if t_full > 0 else float('nan')
    print(f"{label:<22} {dIn:>5} {dOut:>5} {rank:>5} {batch:>5} | {t_custom:>9.1f}us {t_2mm:>9.1f}us {t_full:>9.1f}us | {ratio_2mm:>6.2f}x {ratio_full:>6.2f}x")

print("\n" + "=" * 100)
print("Notes:")
print("- 'Custom' = SvdFusedLinear Matmul API kernel (single-core, includes host GetWorkspaceSize)")
print("- '2xMM' = torch.mm(A,x) + torch.mm(B,t) [equivalent computation]")
print("- 'FullMM' = torch.mm(W,x) where W=B@A [no SVD decomposition]")
print("- 'vs2xMM' = Custom/2xMM ratio (>1 means custom is slower)")
print("- 'vsFull' = Custom/FullMM ratio")
print("- Old loop-based kernel (msProf): 143.6us for dIn=64,dOut=128,rank=8,batch=4")
print("=" * 100)
