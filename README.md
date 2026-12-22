# notch-music

YouTube Music ใน notch ของ Mac: ดูคิวเพลง ค้นหา ฟังอีกครั้ง และดูเพลงยอดนิยมของศิลปิน โดยไม่ต้องสลับหน้าต่าง

โหลดครั้งเดียวได้สองแอปที่ทำงานคู่กัน:

| แอป | มาจาก | ที่แก้เพิ่ม |
|---|---|---|
| Boring Notch | [TheBoredTeam/boring.notch](https://github.com/TheBoredTeam/boring.notch) | [Micosz/boring.notch](https://github.com/Micosz/boring.notch/tree/my-build) |
| YouTube Music | [pear-devs/pear-desktop](https://github.com/pear-devs/pear-desktop) | [Micosz/pear-desktop](https://github.com/Micosz/pear-desktop/tree/notch-api) |

*English: two modified open source apps that put the YouTube Music queue, search and artist pages in the Mac notch. Download the zip from Releases, unzip, and run `bash install.sh`. Unofficial, and not made by Google or either original project.*

## ติดตั้ง

ต้องใช้ Mac ชิป Apple (M1 ขึ้นไป) และ macOS 14 ขึ้นไป

1. โหลด `notch-music-arm64.zip` จากหน้า [Releases](https://github.com/Micosz/notch-music/releases/latest) แล้วแตกไฟล์
2. เปิด Terminal พิมพ์ `bash ` (เว้นวรรคท้าย) ลากไฟล์ `install.sh` มาวาง แล้วกด Return

ถ้ามีสองแอปนี้อยู่แล้ว ตัวเดิมจะถูกย้ายไปถังขยะ ไม่ได้ลบทิ้ง

## เปิดครั้งแรก

แอปไม่ได้เซ็นกับ Apple ครั้งแรก macOS จะไม่ยอมเปิด ให้ลองเปิดแอปหนึ่งครั้ง แล้วไปที่ **System Settings → Privacy & Security** กด **Open Anyway** ทำทีละแอป ถ้าไม่สบายใจ อ่านโค้ดแล้ว build เองได้ตามหัวข้อข้างล่าง

1. เปิด **YouTube Music** แล้วล็อกอิน
2. ที่เมนู **Plugins → API Server** กดเปิดใช้ และตั้ง Hostname เป็น `127.0.0.1` เพื่อให้เข้าถึงได้เฉพาะจากเครื่องตัวเอง
3. เปิด **Boring Notch** เลื่อนเมาส์ไปที่ notch เมื่อ YouTube Music ถามว่าจะให้ `boringNotch` เชื่อมต่อไหม ให้กดอนุญาต

อย่าอัปเดตจากในแอป เพราะจะได้ตัวต้นฉบับมาทับ ให้โหลดรุ่นใหม่จากหน้า Releases แทน

## build เอง

ต้องมี Xcode และ Node.js 22 ขึ้นไป

```bash
git clone --recurse-submodules https://github.com/Micosz/notch-music.git
cd notch-music
./build.sh
```

ผลลัพธ์อยู่ที่ `dist/`

ถ้าอยากใช้โค้ดล่าสุดของสอง fork ให้รัน `git submodule update --remote` ก่อน build

## ใบอนุญาต

Boring Notch เป็น GPL-3.0 และ pear-desktop เป็น MIT ใบอนุญาตเต็มอยู่ใน repo ของแต่ละตัว และในโฟลเดอร์ `licenses` ของไฟล์ zip
