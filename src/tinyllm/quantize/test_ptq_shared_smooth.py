import pytest
import torch

from ptq_fake_quant import smooth_scale
from ptq_shared_smooth import shared_group_scale


def test_shared_scale_uses_max_over_stacked_weights():
    x_max = torch.tensor([4.0, 1.0, 9.0, 0.0])
    wq = torch.tensor([[1.0, -2.0, 0.5, 3.0], [0.1, 0.1, 0.1, 0.1]])
    wk = torch.tensor([[0.5, 1.0, -4.0, 2.0]])
    scale = shared_group_scale([x_max, x_max.clone()], [wq, wk], 0.5)
    w_max = torch.tensor([1.0, 2.0, 4.0, 3.0])
    assert torch.equal(scale, smooth_scale(x_max, w_max, 0.5))
    assert scale[3] == 1.0  # kênh không có tín hiệu activation giữ scale 1


def test_single_member_group_matches_per_linear_scale():
    x_max = torch.tensor([2.0, 8.0])
    w = torch.tensor([[1.0, 2.0], [-3.0, 0.5]])
    assert torch.equal(shared_group_scale([x_max], [w], 0.5), smooth_scale(x_max, w.abs().amax(0), 0.5))


def test_rejects_different_activation_statistics():
    with pytest.raises(ValueError):
        shared_group_scale([torch.tensor([1.0]), torch.tensor([2.0])], [torch.ones(1, 1)] * 2, 0.5)
