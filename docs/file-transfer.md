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

The transmission begins with a header that is sent three times, so that a receiver
which misses the start still catches it. It consists of a readable announcement,
which receivers may show, and the description:

    de YT1GS file photo.jpg 31432 bytes
    :<description>

If RSID is on, it is also sent three times before a file.

## Chunks

The lines are sent in chunks of 8, or more if there would be over 200 chunks.
Each chunk begins with a header, line number 0xFFFE:

| Bytes | Content |
| --- | --- |
| 1 | Number of the chunk, from 0 |
| 1 | Number of chunks |
| 27 | Callsign, a space and the QTH, cut off if longer; the rest is 0 |

Descriptions and headers have the same Reed-Solomon parity as the other lines.

## Asking for missing chunks

If a file remains incomplete, the receiving station can ask for the chunks that it
still needs. It sends line number 0xFFFD three times:

| Bytes | Content |
| --- | --- |
| 4 | CRC-32 of the data, which identifies the file |
| 25 | One bit for each chunk, beginning with the lowest bit of the first byte |

The sender then sends the opening and these chunks again. In SignalQuest both are
buttons on the Files page, so nothing is transmitted without an operator.

## Lost lines

A second Reed-Solomon code runs across lines. Byte *i* of each data line of a
group and byte *i* of its parity lines form one codeword. Lines that fail their
CRC are treated as missing, so as many can be restored as there are parity lines.
The sender chooses the redundancy.

The finished file is checked with a CRC-32. Files may be up to 64 KB.

This is a public format without encryption.
