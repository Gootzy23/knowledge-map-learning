from isa import *
from utils import *
from semantic import *

def find_optimal_l1_tiling(M_L2, N_L2, K_L2):
    M_L1 = min(M_L2, 32)
    N_L1 = min(N_L2, 32)
    K1_L1 = min(ceil_div(K_L2, K0), 6)
    return M_L1, N_L1, K1_L1

def find_optimal_l0_tiling(M_L1, N_L1, K1_L1):
    M_L0 = min(M_L1, 16)
    N_L0 = min(N_L1, 16)
    K1_L0 = min(K1_L1, 3)
    return M_L0, N_L0, K1_L0

def op_matmul_tile_twice(left, right, bias):
    M_L2 = left.shape[0]
    N_L2 = right.shape[0]
    K_L2 = left.shape[1]
    assert(K_L2 % K0 == 0)
    assert(K_L2 == right.shape[1])

    K1_L2 = ceil_div(K_L2, K0)
    M_L1, N_L1, K1_L1 = find_optimal_l1_tiling(M_L2, N_L2, K_L2)
    M_L0, N_L0, K1_L0 = find_optimal_l0_tiling(M_L1, N_L1, K1_L1)
    left_k1mk0_l2 = mk_to_k1mk0(left)
    right_k1nk0_l2 = mk_to_k1mk0(right)
    result_mn = torch.zeros((M_L2, N_L2), dtype=torch.float32)
    isa = ISA()

    for l1_m_start_in_l2 in range(0, M_L2, M_L1):
        m_size_l1 = min(M_L1, M_L2 - l1_m_start_in_l2)
        for l1_n_start_in_l2 in range(0, N_L2, N_L1):
            n_size_l1 = min(N_L1, N_L2 - l1_n_start_in_l2)
            for l0_m_start_in_l1 in range(0, m_size_l1, M_L0):
                m_size_l0 = min(M_L0, m_size_l1 - l0_m_start_in_l1)
                for l0_n_start_in_l1 in range(0, n_size_l1, N_L0):
                    n_size_l0 = min(N_L0, n_size_l1 - l0_n_start_in_l1)
                    bias_n1n0_pmb = isa.gdma_mov2pmb(
                        bias, N_L2, l1_n_start_in_l2 + l0_n_start_in_l1, n_size_l0)
                    result_m1n1m0n0_l0 = torch.zeros(
                        (ceil_div(m_size_l0, M0), ceil_div(n_size_l0, N0), M0, N0),
                        dtype=torch.float32)
                    psum_en = False

                    for l1_k1_start_in_l2 in range(0, K1_L2, K1_L1):
                        k1_size_l1 = min(K1_L1, K1_L2 - l1_k1_start_in_l2)
                        left_k1mk0_l1 = isa.gdma_mov2ub(
                            left_k1mk0_l2, M_L2, l1_m_start_in_l2,
                            K1_L2, l1_k1_start_in_l2, m_size_l1, k1_size_l1)
                        right_k1nk0_l1 = isa.gdma_mov2ub(
                            right_k1nk0_l2, N_L2, l1_n_start_in_l2,
                            K1_L2, l1_k1_start_in_l2, n_size_l1, k1_size_l1)

                        for l0_k1_start_in_l1 in range(0, k1_size_l1, K1_L0):
                            k1_size_l0 = min(K1_L0, k1_size_l1 - l0_k1_start_in_l1)
                            left_m1k1m0k0_l0 = isa.ldma_mov2lmb(
                                left_k1mk0_l1, m_size_l1, l0_m_start_in_l1,
                                l0_k1_start_in_l1, m_size_l0, k1_size_l0)
                            right_n1k1n0k0_l0 = isa.ldma_mov2rmb(
                                right_k1nk0_l1, n_size_l1, l0_n_start_in_l1,
                                l0_k1_start_in_l1, n_size_l0, k1_size_l0)
                            result_m1n1m0n0_l0 = isa.mxu_matmul(
                                left_m1k1m0k0_l0, right_n1k1n0k0_l0,
                                bias_n1n0_pmb, result_m1n1m0n0_l0,
                                m_size_l0, n_size_l0, k1_size_l0,
                                not psum_en, psum_en, dtype='fp16')
                            psum_en = True

                    result_n1mn0 = isa.aru(
                        m_size_l0, n_size_l0,
                        result_m1n1m0n0_l0, True, None, False,
                        None, False, False, False, False, None,
                        False, False, False, False, False, False,
                        False, False, None, None, False, False, False, False,
                        False, False, None, False, 1, True, False)
                    result_l0 = k1mk0_to_mk(result_n1mn0, n_size_l0)
                    m_start = l1_m_start_in_l2 + l0_m_start_in_l1
                    n_start = l1_n_start_in_l2 + l0_n_start_in_l1
                    result_mn[m_start:m_start+m_size_l0,
                              n_start:n_start+n_size_l0] = result_l0
    return result_mn

def op_matmul_tile_once(left, right, bias):
    M_L2 = left.shape[0]
    N_L2 = right.shape[0]
    K_L2 = left.shape[1]
    assert(K_L2 % K0 == 0)
    assert(K_L2 == right.shape[1])

    K1_L2 = ceil_div(K_L2, K0)
    M_L0, N_L0, K1_L0 = find_optimal_l1_tiling(M_L2, N_L2, K_L2)
    left_k1mk0_l2 = mk_to_k1mk0(left)
    right_k1nk0_l2 = mk_to_k1mk0(right)
    result_mn = torch.zeros((M_L2, N_L2), dtype=torch.float32)
    isa = ISA()

    for l0_m_start_in_l2 in range(0, M_L2, M_L0):
        m_size_l0 = min(M_L0, M_L2 - l0_m_start_in_l2)
        for l0_n_start_in_l2 in range(0, N_L2, N_L0):
            n_size_l0 = min(N_L0, N_L2 - l0_n_start_in_l2)
            bias_n1n0_pmb = isa.gdma_mov2pmb(bias, N_L2, l0_n_start_in_l2, n_size_l0)
            result_m1n1m0n0_l0 = torch.zeros(
                (ceil_div(m_size_l0, M0), ceil_div(n_size_l0, N0), M0, N0),
                dtype=torch.float32)

            for l0_k1_start_in_l2 in range(0, K1_L2, K1_L0):
                k1_size_l0 = min(K1_L0, K1_L2 - l0_k1_start_in_l2)
                left_m1k1m0k0_l0 = isa.gdma_mov2lmb(
                    left_k1mk0_l2, M_L2, l0_m_start_in_l2,
                    K1_L2, l0_k1_start_in_l2, m_size_l0, k1_size_l0)
                right_n1k1n0k0_l0 = isa.gdma_mov2rmb(
                    right_k1nk0_l2, N_L2, l0_n_start_in_l2,
                    K1_L2, l0_k1_start_in_l2, n_size_l0, k1_size_l0)
                result_m1n1m0n0_l0 = isa.mxu_matmul(
                    left_m1k1m0k0_l0, right_n1k1n0k0_l0,
                    bias_n1n0_pmb, result_m1n1m0n0_l0,
                    m_size_l0, n_size_l0, k1_size_l0,
                    l0_k1_start_in_l2 == 0,
                    l0_k1_start_in_l2 != 0, dtype='fp16')

            result_n1mn0 = isa.aru(
                m_size_l0, n_size_l0,
                result_m1n1m0n0_l0, True, None, False,
                None, False, False, False, False, None,
                False, False, False, False, False, False,
                False, False, None, None, False, False, False, False,
                False, False, None, False, 1, True, False)
            result_l0 = k1mk0_to_mk(result_n1mn0, n_size_l0)
            result_mn[l0_m_start_in_l2:l0_m_start_in_l2+m_size_l0,
                      l0_n_start_in_l2:l0_n_start_in_l2+n_size_l0] = result_l0
    return result_mn

def op_matmul_transpose(left, right, bias):
    """
    该算子用于实现QK^T
    """
    M_L2 = left.shape[0]
    K_L2 = left.shape[1]
    N_L2 = right.shape[1]
    assert(K_L2 % K0 == 0)
    assert(K_L2 == right.shape[0])

    K1_L2 = ceil_div(K_L2, K0)
    M_L0, N_L0, K1_L0 = find_optimal_l1_tiling(M_L2, N_L2, K_L2)
    left_k1mk0_l2 = mk_to_k1mk0(left)
    right_k1nk0_l2 = mk_to_k1mk0(right.transpose(0, 1))
    result_mn = torch.zeros((M_L2, N_L2), dtype=torch.float32)
    isa = ISA()

    for l0_m_start_in_l2 in range(0, M_L2, M_L0):
        m_size_l0 = min(M_L0, M_L2 - l0_m_start_in_l2)
        for l0_n_start_in_l2 in range(0, N_L2, N_L0):
            n_size_l0 = min(N_L0, N_L2 - l0_n_start_in_l2)
            bias_n1n0_pmb = isa.gdma_mov2pmb(bias, N_L2, l0_n_start_in_l2, n_size_l0)
            result_m1n1m0n0_l0 = torch.zeros(
                (ceil_div(m_size_l0, M0), ceil_div(n_size_l0, N0), M0, N0),
                dtype=torch.float32)

            for l0_k1_start_in_l2 in range(0, K1_L2, K1_L0):
                k1_size_l0 = min(K1_L0, K1_L2 - l0_k1_start_in_l2)
                left_m1k1m0k0_l0 = isa.gdma_mov2lmb(
                    left_k1mk0_l2, M_L2, l0_m_start_in_l2,
                    K1_L2, l0_k1_start_in_l2, m_size_l0, k1_size_l0)
                right_k1nk0_l1 = isa.gdma_mov2ub(
                    right_k1nk0_l2, N_L2, l0_n_start_in_l2,
                    K1_L2, l0_k1_start_in_l2, n_size_l0, k1_size_l0)
                right_n1k1n0k0_l0 = isa.ldma_mov2rmb_transpose(
                    right_k1nk0_l1, n_size_l0, 0, 0,
                    n_size_l0, k1_size_l0)
                result_m1n1m0n0_l0 = isa.mxu_matmul(
                    left_m1k1m0k0_l0, right_n1k1n0k0_l0,
                    bias_n1n0_pmb, result_m1n1m0n0_l0,
                    m_size_l0, n_size_l0, k1_size_l0,
                    l0_k1_start_in_l2 == 0,
                    l0_k1_start_in_l2 != 0, dtype='fp16')

            result_n1mn0 = isa.aru(
                m_size_l0, n_size_l0,
                result_m1n1m0n0_l0, True, None, False,
                None, False, False, False, False, None,
                False, False, False, False, False, False,
                False, False, None, None, False, False, False, False,
                False, False, None, False, 1, True, False)
            result_l0 = k1mk0_to_mk(result_n1mn0, n_size_l0)
            result_mn[l0_m_start_in_l2:l0_m_start_in_l2+m_size_l0,
                      l0_n_start_in_l2:l0_n_start_in_l2+n_size_l0] = result_l0
    return result_mn
