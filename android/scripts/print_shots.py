"""Prints a small copy of every picture in a folder into the log. usage: print_shots.py <folder>"""
import base64, io, os, sys
from PIL import Image

folder = sys.argv[1]
for name in sorted(os.listdir(folder)):
    if not name.endswith(".png"):
        continue
    try:
        picture = Image.open(os.path.join(folder, name)).convert("RGB")
    except Exception as problem:  # a picture that was not taken is an empty file
        print(f"NO PICTURE {name}: {problem}")
        continue
    # Half the dots of a telephone's screen: letters stay readable and the log stays small.
    longer = max(picture.size)
    if longer > 1200:
        k = 1200 / longer
        picture = picture.resize((round(picture.width * k), round(picture.height * k)), Image.LANCZOS)
    out = io.BytesIO()
    picture.save(out, "JPEG", quality=72, optimize=True)
    text = base64.b64encode(out.getvalue()).decode()
    print(f"IMG-BEGIN android_{name[:-4]}")
    for i in range(0, len(text), 120):
        print(text[i:i + 120])
    print("IMG-END")
