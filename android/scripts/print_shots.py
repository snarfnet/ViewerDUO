"""Prints a small copy of every picture in a folder into the log, or of those whose names begin in a given way, or of
those among them that are newer than a given file.
usage: print_shots.py <folder> [beginning of the names [a file the pictures must be newer than]]"""
import base64, io, os, sys
from PIL import Image

folder = sys.argv[1]
beginning = sys.argv[2] if len(sys.argv) > 2 else ""
since = os.path.getmtime(sys.argv[3]) if len(sys.argv) > 3 else 0
for name in sorted(os.listdir(folder)):
    if not name.endswith(".png") or not name.startswith(beginning) or os.path.getmtime(os.path.join(folder, name)) < since:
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
