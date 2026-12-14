"""Makes the two MobileSAM files the app ships in android/app/src/main/assets/cutout/.

The originals are the ONNX export at huggingface.co/Acly/MobileSAM, revision 0d3b403339b4674a82493d5e97964dd78089ddc8:

    mobile_sam_image_encoder.onnx  28157093 bytes  sha256 580f5fb648ea1062c0aabc26217aed56921985f03f0cbbd852bba81d760cc749
    sam_mask_decoder_multi.onnx    16496559 bytes  sha256 8976b90a87ba50a6a72217a5ff994f7d25ce16f2229fcc1ed259e1294c622ffe

Each big weight is stored as int8 with one scale for each channel, and turned back into fp32 by nodes in the model, so
ONNX Runtime computes in fp32 as before. The two files come out at 15.6 MB instead of 44.7 MB.

Usage, with the originals in one folder:

    python shrink_mobilesam.py <folder with the originals> ../android/app/src/main/assets/cutout

Needs: pip install onnx numpy
"""
import os
import sys

import numpy as np
import onnx
from onnx import TensorProto, helper, numpy_helper

FILES = {
    'mobile_sam_image_encoder.onnx': 'mobilesam_encoder.onnx',
    'sam_mask_decoder_multi.onnx': 'mobilesam_decoder.onnx',
}

# Smaller tensors are left alone: they save next to nothing.
SMALLEST = 1024


def shrink(path, target):
    model = onnx.load(path)
    graph = model.graph
    # The axis that has a scale of its own for each of its entries: the output channels of the operator.
    axis_of = {}
    for node in graph.node:
        if node.op_type == 'Conv' and len(node.input) > 1:
            axis_of[node.input[1]] = 0
        elif node.op_type in ('ConvTranspose', 'MatMul') and len(node.input) > 1:
            axis_of[node.input[1]] = 1

    keep, added, nodes = [], [], []
    for init in graph.initializer:
        value = numpy_helper.to_array(init) if init.data_type == TensorProto.FLOAT else None
        if value is None or value.size < SMALLEST:
            keep.append(init)
            continue
        name = init.name
        axis = axis_of.get(name, 0)
        if axis >= value.ndim:
            axis = 0
        others = tuple(i for i in range(value.ndim) if i != axis)
        peak = np.abs(value).max(axis=others, keepdims=True) if others else np.abs(value)
        scale = np.where(peak == 0, 1, peak / 127).astype(np.float32)
        packed = np.clip(np.round(value / scale), -127, 127).astype(np.int8)
        added.append(numpy_helper.from_array(packed, name + '_small'))
        added.append(numpy_helper.from_array(scale, name + '_scale'))
        nodes.append(helper.make_node('Cast', [name + '_small'], [name + '_wide'], to=TensorProto.FLOAT))
        nodes.append(helper.make_node('Mul', [name + '_wide', name + '_scale'], [name]))

    shrunk = {output for node in nodes for output in node.output}
    inputs = [i for i in graph.input if i.name not in shrunk]
    all_nodes = nodes + list(graph.node)
    del graph.initializer[:], graph.node[:], graph.input[:]
    graph.initializer.extend(keep + added)
    graph.node.extend(all_nodes)
    graph.input.extend(inputs)
    onnx.save(model, target)


def main():
    if len(sys.argv) != 3:
        sys.exit(__doc__)
    source, out = sys.argv[1:3]
    os.makedirs(out, exist_ok=True)
    for original, name in FILES.items():
        target = os.path.join(out, name)
        shrink(os.path.join(source, original), target)
        print(f'{name}: {os.path.getsize(target)} bytes')


if __name__ == '__main__':
    main()
