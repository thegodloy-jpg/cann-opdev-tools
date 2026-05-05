"""
Benchmark SvdFusedLinear (Matmul API version) vs torch.mm two-step.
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
libascendcl.aclrtSynchronizeDevice.restype = ctypes.c_int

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


def benchmark_custom_op(dIn, dOut, rank, batch, warmup=10, repeat=100):
    A = torch.randn(rank, dIn, dtype=torch.float16, device='npu:0').contiguous()
    B = torch.randn(dOut, rank, dtype=torch.float16, device='npu:0').contiguous()
    x = torch.randn(dIn, batch, dtype=torch.float16, device='npu:0').contiguous()
    y = torch.zeros(dOut, batch, dtype=torch.float16, device='npu:0').contiguous()

    x_acl = make_acl_tensor(x)
    a_acl = make_acl_tensor(A)
    b_acl = make_acl_tensor(B)
    y_acl = make_acl_tensor(y)

    stream = torch.npu.current_stream().npu_stream

    # Warmup
    for _ in range(warmup):
        ws_size = ctypes.c_uint64(0)
        executor = ctypes.c_void_p(0)
        ret = libopapi.aclnnSvdFusedLinearGetWorkspaceSize(
            ctypes.c_void_p(x_acl), ctypes.c_void_p(a_acl),
            ctypes.c_void_p(b_acl), ctypes.c_void_p(y_acl),
            ctypes.byref(ws_size), ctypes.byref(executor)
        )
        ws_ptr = ctypes.c_void_p(0)
        if ws_size.value > 0:
            libascendcl.aclrtMalloc(ctypes.byref(ws_ptr), ctypes.c_size_t(ws_size.value), ctypes.c_int(0))
        ret = libopapi.aclnnSvdFusedLinear(ws_ptr, ws_size, executor, ctypes.c_void_p(stream))
        torch.npu.synchronize()
        if ws_ptr.value:
            libascendcl.aclrtFree(ws_ptr)

    # Allocate workspace once for timing
    ws_size = ctypes.c_uint64(0)
    executor = ctypes.c_void_p(0)
    ret = libopapi.aclnnSvdFusedLinearGetWorkspaceSize(
        ctypes.c_void_p(x_acl), ctypes.c_void_p(a_acl),
        ctypes.c_void_p(b_acl), ctypes.c_void_p(y_acl),
        ctypes.byref(ws_size), ctypes.byref(executor)
    )
    ws_ptr = ctypes.c_void_p(0)
    if ws_size.value > 0:
        libascendcl.aclrtMalloc(ctypes.byref(ws_ptr), ctypes.c_size_t(ws_size.value), ctypes.c_int(0))

    torch.npu.synchronize()
    t0 = time.perf_counter()
    for _ in range(repeat):
        ws_size2 = ctypes.c_uint64(0)
        executor2 = ctypes.c_void_p(0)
        ret = libopapi.aclnnSvdFusedLinearGetWorkspaceSize(
            ctypes.c_void_p(x_acl), ctypes.c_void_p(a_acl),
            ctypes.c_void_p(b_acl), ctypes.c_void_p(y_acl),
            ctypes.byref(ws_size2), ctypes.byref(executor2)
        )
        ret = libopapi.aclnnSvdFusedLinear(ws_ptr, ws_size2, executor2, ctypes.c_void_p(stream))
    torch.npu.synchronize()
    t1 = time.perf_counter()

    elapsed_us = (t1 - t0) / repeat * 1e6

    if ws_ptr.value:
        libascendcl.aclrtFree(ws_ptr)

    return elapsed_us


def benchmark_torch_mm(dIn, dOut, rank, batch, warmup=10, repeat=100):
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


configs = [
    (64,   128,  16,  16),
    (256,  512,  32,  32),
    (512,  1024, 64,  64),
    (1024, 2048, 128, 128),
    (2048, 4096, 256, 256),
    (4096, 4096, 512, 512),
]

print(f"{'dIn':>6} {'dOut':>6} {'rank':>6} {'batch':>6} | {'Custom(us)':>12} {'torch.mm(us)':>12} {'Speedup':>8}")
print("-" * 72)

for dIn, dOut, rank, batch in configs:
    try:
        t_custom = benchmark_custom_op(dIn, dOut, rank, batch)
    except Exception as e:
        t_custom = float('nan')
        print(f"  Custom op error: {e}")

    try:
        t_torch = benchmark_torch_mm(dIn, dOut, rank, batch)
    except Exception as e:
        t_torch = float('nan')
        print(f"  torch.mm error: {e}")

    if t_custom > 0 and t_torch > 0:
        speedup = t_torch / t_custom
        print(f"{dIn:>6} {dOut:>6} {rank:>6} {batch:>6} | {t_custom:>12.1f} {t_torch:>12.1f} {speedup:>8.2f}x")
    else:
        print(f"{dIn:>6} {dOut:>6} {rank:>6} {batch:>6} | {t_custom:>12.1f} {t_torch:>12.1f}      N/A")

print("\nDone.")
