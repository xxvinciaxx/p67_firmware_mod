"""Inert local CPC2 records. tests/p67_mailbox.py compares each byte to the C implementation."""
import struct

HEADER = struct.Struct("<I4H6I")
DEVICE = struct.Struct("<6IiII48sI")


def records(target_id):
    target = target_id.encode("ascii")
    if not 0 < len(target) < 48:
        raise ValueError("Expected a NUL-terminated Supervisor target ID")
    result = {}
    for seq, last_error in ((1, 0), (2, -6)):
        # Local QUERY_DEVICE, ABI 2.0. Neither record carries an address.
        result[f"query{seq}"] = HEADER.pack(0x43504332, 36, 1, 2, 0, 36, 9, seq, 0, 0, 0)
        payload = DEVICE.pack(0x43514431, 88, 1, 0, 0, 0, last_error, 0, 0, target, 0)
        result[f"reply{seq}"] = HEADER.pack(0x43504332, 36, 2, 2, 0, 124, 9, seq, 0, 5, 88) + payload
    return result
