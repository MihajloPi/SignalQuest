# File transfer format

Files are sent as lines of text, so any mode with upper and lower case letters
can carry them. The reference is `app/lib/file_transfer.dart`.

## Lines

Each line is a colon and 56 characters of standard base64, which hold 42 bytes:

| Bytes | Content |
| --- | --- |
| 1 | Transfer number |
| 2 | Line number |
| 29 | Payload |
| 2 | CRC-16 (polynomial 0x1021, start 0xFFFF) of the bytes above |
| 8 | Reed-Solomon parity: corrects 4 wrong bytes in the line |

Line number 0xFFFF is the description of the transfer. It is repeated, so that a
receiver that starts late still learns what is being sent.

Its payload holds, with the highest byte first:

| Bytes | Content |
| --- | --- |
| 4 | Size of the data: 2 bytes, the name, and the file, compressed if that is shorter |
| 4 | CRC-32 of the data |
| 1 | Parity lines per group |
| 4 | Size of the file itself; 0 from senders that do not tell it |

Before the lines there is a readable announcement, which receivers may show:
`de YT1GS file photo.jpg 31432 bytes`.

## Lost lines

A second Reed-Solomon code runs across lines. Byte *i* of each data line of a
group and byte *i* of its parity lines form one codeword. Lines that fail their
CRC are treated as missing, so as many can be restored as there are parity lines.
The sender chooses the redundancy.

The finished file is checked with a CRC-32. Files may be up to 64 KB.

This is a public format without encryption.
