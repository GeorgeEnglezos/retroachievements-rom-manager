"""Writes every master from two 1024 px or larger renders. python export.py <folder with app-icon.png and app-icon-small.png>
Then run `dart run flutter_launcher_icons` for Android, iOS and macOS."""
import sys
from pathlib import Path
from PIL import Image
root = Path(__file__).resolve().parents[3]
big, small = (Image.open(Path(sys.argv[1])/f).convert('RGBA') for f in ('app-icon.png', 'app-icon-small.png'))
fit = lambda im, n: im.resize((n, n), Image.LANCZOS)
for f in ('assets/thumbnail.png', 'icon.png'): fit(big, 1024).save(root/f, optimize=True)
sizes = [16, 20, 24, 32, 40, 48, 64, 128, 256]
im = [fit(small if n < 40 else big, n) for n in sizes]
im[-1].save(root/'windows/runner/resources/app_icon.ico', sizes=[(n, n) for n in sizes], append_images=im[:-1], bitmap_format='bmp')
