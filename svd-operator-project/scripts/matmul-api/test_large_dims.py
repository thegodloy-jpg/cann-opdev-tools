import torch
import torch_npu
import ctypes

torch.npu.set_device('npu:0')

libascendcl = ctypes.CDLL("libascendcl.so")
libopapi = ctypes.CDLL("libcust_opapi.so")
libnnopbase = ctypes.CDLL("libnnopbase.so")
libnnopbase.aclCreateTensor.restype = ctypes.c_void_p
libopapi.aclnnSvdFusedLinearGetWorkspaceSize.restype = ctypes.c_int
libopapi.aclnnSvdFusedLinear.restype = ctypes.c_int

# Use larger dimensions where all >= 16 (BLOCK_CUBE)
dIn, dOut, rank, batch = 64, 128, 16, 16
print(f"Testing with dIn={dIn}, dOut={dOut}, rank={rank}, batch={batch}")

x = torch.randn(dIn, batch, dtype=torch.float16).npu()
A = torch.randn(rank, dIn, dtype=torch.float16).npu()
B = torch.randn(dOut, rank, dtype=torch.float16).npu()
y = torch.zeros(dOut, batch, dtype=torch.float16).npu()

def make_acl_tensor(t):
    shape = list(t.shape)
    ndim = len(shape)
    strides = list(t.stride())
    dims_arr = (ctypes.c_int64 * ndim)(*shape)
    strides_arr = (ctypes.c_int64 * ndim)(*strides)
    storage_dims = (ctypes.c_int64 * ndim)(*shape)
    return libnnopbase.aclCreateTensor(
        dims_arr, ctypes.c_uint64(ndim),
        ctypes.c_int(1),
        strides_arr, ctypes.c_int64(0),
        ctypes.c_int(2),
        storage_dims, ctypes.c_uint64(ndim),
        ctypes.c_void_p(t.data_ptr())
    )

x_acl = make_acl_tensor(x)
a_acl = make_acl_tensor(A)
b_acl = make_acl_tensor(B)
y_acl = make_acl_tensor(y)

workspace_size = ctypes.c_uint64(0)
executor = ctypes.c_void_p(0)

ret = libopapi.aclnnSvdFusedLinearGetWorkspaceSize(
    ctypes.c_void_p(x_acl), ctypes.c_void_p(a_acl),
    ctypes.c_void_p(b_acl), ctypes.c_void_p(y_acl),
    ctypes.byref(workspace_size), ctypes.byref(executor)
)
print(f"GetWorkspaceSize ret={ret}, size={workspace_size.value}")
assert ret == 0, f"GetWorkspaceSize failed: {ret}"

workspace_ptr = ctypes.c_void_p(0)
if workspace_size.value > 0:
    libascendcl.aclrtMalloc.restype = ctypes.c_int
    libascendcl.aclrtMalloc(
        ctypes.byref(workspace_ptr),
        ctypes.c_size_t(workspace_size.value),
        ctypes.c_int(0)
    )

stream = torch.npu.current_stream().npu_stream

ret = libopapi.aclnnSvdFusedLinear(
    workspace_ptr, workspace_size, executor,
    ctypes.c_void_p(stream)
)
print(f"Execute ret={ret}")
assert ret == 0, f"Execute failed: {ret}"

torch.npu.synchronize()
print("Op executed successfully!")

# Verify correctness
expected = B.cpu() @ (A.cpu() @ x.cpu())
y_cpu = y.cpu()
max_err = (y_cpu - expected).abs().max().item()
rel_err = max_err / expected.abs().max().item() if expected.abs().max().item() > 0 else 0
print(f"Max abs error: {max_err:.6f}")
print(f"Max rel error: {rel_err:.6f}")
print(f"Result correct: {max_err < 1.0}")

if workspace_ptr.value and workspace_size.value > 0:
    libascendcl.aclrtFree(workspace_ptr)
