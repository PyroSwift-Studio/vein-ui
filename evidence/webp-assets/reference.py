"""Read checked-in original fixtures through an independent AnimDecoder.
Pillow 11.3.0 (libwebp 1.5.0 used on the observed host). No production dependency.
"""
from pathlib import Path
import re
from PIL import Image, features, __version__
print(f"Pillow={__version__} libwebp={features.version('webp')}")
for path in sorted(Path(__file__).parent.glob("*.webp")):
    source = (Path(__file__).parents[2] / "fixtures/webp-assets/fixture.blood").read_text()
    literal = re.search(rf"fn {path.stem}\(\) -> Vec<u8> \{{ \[(.*?)\] \}}", source).group(1)
    assert bytes(map(int, re.findall(r"(\d+)u8", literal))) == path.read_bytes()
    im = Image.open(path)
    print(path.name, im.size, im.info)
    for i in range(im.n_frames):
        im.seek(i)
        pixels = im.convert("RGBA")
        print(i, im.info["duration"], im.info["timestamp"], pixels.tobytes().hex())
