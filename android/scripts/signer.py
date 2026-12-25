#!/usr/bin/env python3
"""Says with which key an APK is signed.

    python3 signer.py app.apk            prints the SHA-256 of the signer's certificate
    python3 signer.py app.apk <sha-256>  and ends with 1 if it is not that one

A newer build goes on over the one on a reader's telephone only if both are signed with the same key, and the shelf
stays only then. So CI asks this of every app it builds: the answer has to be the key in ../preview.keystore.

The certificate is read where Android itself reads it: in the block that stands between the files of the archive and
the list of them (APK Signature Scheme v2, or v3 where there is no v2). Nothing but Python is needed for it. Whether
the signature holds is not looked into here: the telephone the app is put on does that.
"""
import hashlib
import struct
import sys

MAGIC = b"APK Sig Block 42"
SCHEMES = ((0x7109871A, "v2"), (0xF05368C0, "v3"))


def signing_block(data):
    """The pairs of number and content in the block before the list of the archive's files."""
    end = data.rfind(b"PK\x05\x06")
    if end < 0:
        raise ValueError("no archive: the end of its list of files is not there")
    listed_from = struct.unpack_from("<I", data, end + 16)[0]
    if listed_from < 32 or data[listed_from - 16:listed_from] != MAGIC:
        raise ValueError("not signed the way telephones ask for (no signing block before the list of files)")
    size = struct.unpack_from("<Q", data, listed_from - 24)[0]
    start = listed_from - size - 8
    if start < 0 or struct.unpack_from("<Q", data, start)[0] != size:
        raise ValueError("the signing block does not say the same size at both its ends")
    pairs, at, stop = {}, start + 8, listed_from - 24
    while at < stop:
        length = struct.unpack_from("<Q", data, at)[0]
        if length < 4 or at + 8 + length > stop:
            raise ValueError("the signing block is cut short")
        number = struct.unpack_from("<I", data, at + 8)[0]
        pairs[number] = data[at + 12:at + 8 + length]
        at += 8 + length
    return pairs


def first(data, at=0):
    """What stands at `at` with its length before it, and where the next thing begins."""
    if at + 4 > len(data):
        raise ValueError("the signing block is cut short")
    length = struct.unpack_from("<I", data, at)[0]
    if at + 4 + length > len(data):
        raise ValueError("the signing block is cut short")
    return data[at + 4:at + 4 + length], at + 4 + length


def certificates(scheme):
    """The certificate of every signer. v2 and v3 agree as far as this goes: digests first, then the certificates."""
    found = []
    signers, _ = first(scheme)
    at = 0
    while at < len(signers):
        signer, at = first(signers, at)
        signed, _ = first(signer)
        _digests, after = first(signed)
        chain, _ = first(signed, after)
        if not chain:
            raise ValueError("a signer without a certificate")
        found.append(first(chain)[0])
    return found


def main(argv):
    if len(argv) not in (2, 3):
        print(__doc__)
        return 2
    with open(argv[1], "rb") as file:
        data = file.read()
    pairs = signing_block(data)
    for number, name in SCHEMES:
        if number in pairs:
            found = certificates(pairs[number])
            break
    else:
        raise ValueError("signed neither with scheme v2 nor with v3")
    if len(found) != 1:
        raise ValueError("%d signers, where one is expected" % len(found))
    print_of = hashlib.sha256(found[0]).hexdigest()
    print("signed (%s) with the key whose certificate has the SHA-256 %s" % (name, print_of))
    if len(argv) == 3:
        wanted = argv[2].replace(":", "").strip().lower()
        if print_of != wanted:
            print("NOT the key expected: %s" % wanted)
            return 1
        print("that is the key expected")
    return 0


if __name__ == "__main__":
    try:
        sys.exit(main(sys.argv))
    except (ValueError, struct.error, OSError) as problem:
        print("signer.py: %s" % problem)
        sys.exit(1)
