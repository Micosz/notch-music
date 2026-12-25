# notch-music

YouTube Music ใน notch ของ Mac: ดูคิวเพลง ค้นหา ฟังอีกครั้ง และดูเพลงยอดนิยมของศิลปิน โดยไม่ต้องสลับหน้าต่าง

ฝั่ง Mac โหลดครั้งเดียวได้สองแอปที่ทำงานคู่กัน ส่วนฝั่ง Windows เป็นรุ่นทดลอง:

| โฟลเดอร์ | แอป | มาจาก |
|---|---|---|
| `boring.notch` | Boring Notch (Swift) | [TheBoredTeam/boring.notch](https://github.com/TheBoredTeam/boring.notch) |
| `pear-desktop` | YouTube Music (TypeScript) | [pear-devs/pear-desktop](https://github.com/pear-devs/pear-desktop) |
| `windows` | notch สำหรับ Windows (C#) | เขียนใหม่ใน repo นี้ |

โค้ดทุกแอปอยู่ใน repo นี้ครบ รวมส่วนที่แก้เพิ่มแล้ว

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
3. เปิด **Boring Notch** เลื่อนเมาส์ไปที่ notch เมื่อ YouTube Music ถามว่าจะให้ชื่อที่ขึ้นต้นด้วย `boringNotch-` ตามด้วยชื่อเครื่องเชื่อมต่อไหม ให้กดอนุญาต

ถ้าจะอัปเดต ให้โหลดรุ่นใหม่จากหน้า [Releases](https://github.com/Micosz/notch-music/releases/latest) ปุ่มอัปเดตในทั้งสองแอปเปิดหน้านั้นให้ YouTube Music แจ้งตามรุ่นของต้นฉบับ จึงอาจแจ้งก่อนที่หน้านั้นจะมีรุ่นใหม่ อย่าโหลดตัวต้นฉบับมาทับ

## แก้โค้ดและ build เอง

ต้องมี Xcode และ Node.js 22 ขึ้นไป

```bash
git clone https://github.com/Micosz/notch-music.git
cd notch-music
./build.sh
bash ~/Library/Caches/notch-music/dist/notch-music/install.sh
```

คำสั่งสุดท้ายติดตั้งแอปที่เพิ่ง build แทนตัวเดิมในเครื่อง

ไฟล์ที่ได้จากการ build ทั้งหมดอยู่ที่ `~/Library/Caches/notch-music` ไม่ได้อยู่ใน repo จึงวาง repo ไว้ใน Google Drive ได้ และลบโฟลเดอร์นั้นเมื่อไหร่ก็ได้ถ้าอยากได้พื้นที่คืน

`MediaRemoteAdapter.framework` เก็บเป็น zip เพราะ Google Drive ทำ symlink ข้างในพัง Xcode จะแตกไฟล์ให้เองตอน build

## Windows (รุ่นทดลอง)

โฟลเดอร์ `windows` คือ notch สำหรับ Windows 11 เขียนใหม่ด้วย C# (WPF) โดยใช้ดีไซน์ของฝั่ง Mac ตอนนี้มีแคปซูลกลางขอบบนจอ เพลงที่เล่นอยู่ คิวเพลง ค้นหา ฟังอีกครั้ง หน้าศิลปิน และหน้าเปิดแอป ส่วนความสว่างและฝากไฟล์ยังไม่มี

ต้องมี [.NET SDK 10](https://dotnet.microsoft.com/download) ขึ้นไป รันจากโฟลเดอร์ของ repo

```powershell
dotnet run --project windows -c Release
```

- เพลงที่เล่นอยู่มาจาก Windows เอง ใช้ได้กับทุกแอปโดยไม่ต้องตั้งค่า
- ชี้รูปลำโพงข้างปุ่มเล่นเพื่อปรับเสียงของ YouTube Music ลากเส้นหรือหมุนล้อเมาส์ก็ได้ กดลำโพงเพื่อปิดเสียง
- ไอคอนที่สามด้านบนปรับเสียงแยกแต่ละแอป เช่น ลดเสียงเกมแต่เพิ่ม Discord ค่าเดียวกับ Volume mixer ของ Windows ซึ่งจำไว้ให้ แอปจะขึ้นเมื่อเริ่มใช้เสียง
- กดเพลย์ลิสต์หรืออัลบั้มในฟังอีกครั้งเพื่อดูรายชื่อเพลงก่อน แล้วเลือกเล่นจากเพลงไหนก็ได้ (แสดง 100 เพลงแรก)
- คิวและค้นหาใช้แอป YouTube Music ([pear-desktop](https://github.com/pear-devs/pear-desktop/releases)) ตัวปกติได้ แต่ฟังอีกครั้งกับหน้าศิลปินต้องใช้ตัวใน repo นี้ build ได้จากโฟลเดอร์ `pear-desktop` (ต้องมี Node.js 22 ขึ้นไป) ด้วย `npx pnpm@12 install`, `npx pnpm@12 build` แล้ว `npx pnpm@12 exec electron-builder --win dir:x64 -p never` แอปจะอยู่ที่ `pear-desktop\pack\win-unpacked`
- ตั้งค่าใน YouTube Music: เปิด **Plugins → API Server** ตั้ง Hostname เป็น `127.0.0.1` และ Port เป็น `26538` แล้วกด **เชื่อมต่อ** ใน notch
- ขึ้นทุกจอที่ต่ออยู่ และขยายโชว์ชื่อเพลงชั่วครู่เมื่อเปลี่ยนเพลง
- หน้าแอปดึงทางลัดจากโฟลเดอร์ Start Menu ของผู้ใช้ (`%APPDATA%\Microsoft\Windows\Start Menu\Programs`) เพิ่มหรือลบทางลัดในนั้นแล้วหน้าแอปจะเปลี่ยนตาม ชี้โฟลเดอร์ค้างไว้เพื่อดูแอปข้างใน กดไอคอนเพื่อเปิดแอปหรือดึงขึ้นมาข้างหน้า กดอีกทีเพื่อพับ ลากไอคอนเพื่อเรียงใหม่ได้ แอปอื่นที่เปิดอยู่จะต่อท้ายแถว คลิกขวาที่ไอคอนเพื่อปิดแอป หรือเก็บแอปนั้นไว้ในแถบ
- อยากให้เปิดเองพร้อม Windows ให้ใส่ทางลัดของ `NotchMusic.exe` ในโฟลเดอร์ `shell:startup`
- เมื่อไม่มีหน้าต่างเต็มจอหรือขยายเต็ม แคปซูลจะใหญ่ขึ้นและบอกชื่อเพลง ศิลปิน เวลา และเล่นถึงไหนแล้ว ถ้ามีจะหดเหลือปกกับคลื่นเสียง แยกกันแต่ละจอ
- แคปซูลอยู่บนจอตลอด แม้มีแอปเต็มจอ ยกเว้นเกมที่ตั้งเป็น Exclusive Fullscreen ปิดแอปได้โดยคลิกขวาที่แคปซูล

### เปิดให้ Mac สั่งเพลงที่คอม

notch บน Mac เลือกได้ว่าจะให้เพลงดังที่ Mac หรือที่คอม Windows ในเน็ตบ้านเดียวกัน ทั้งสองเครื่องต้องใช้ YouTube Music และ notch จาก repo นี้รุ่นเดียวกัน

ที่คอม

1. ใน **Settings → Network & internet** ของ Windows ตั้งเน็ตบ้านเป็น **Private network**
2. เปิด PowerShell แบบ Run as administrator แล้วเปิด port ให้เฉพาะเครื่องในเน็ตบ้าน

   ```powershell
   New-NetFirewallRule -DisplayName "notch-music" -Direction Inbound -Action Allow -Protocol TCP -LocalPort 26538 -Profile Private -RemoteAddress LocalSubnet
   ```

3. ใน YouTube Music เปิด **Plugins → API Server** ตั้ง Hostname เป็น `0.0.0.0` และ **Authorization strategy** เป็น **Authorize at first request** เท่านั้น ถ้า Windows ถามเรื่อง firewall ให้เลือกเฉพาะ Private

ที่ Mac

1. ใน **Settings → Media** ของ Boring Notch ใส่ชื่อหรือ IP ของคอม (ดู IP ได้จากคำสั่ง `ipconfig` ที่คอม) แล้วกดบันทึก
2. เปิด notch กดปุ่มรูปแล็ปท็อปมุมขวาบน เมื่อ macOS ถามเรื่องเครือข่ายในบ้านให้อนุญาต แล้วไปกดอนุญาตที่คอมหนึ่งครั้ง

ปุ่มเป็นรูปจอเมื่อกำลังคุมคอม กดซ้ำเพื่อกลับมาเล่นที่ Mac สลับแล้ว YouTube Music ของอีกเครื่องจะหยุด (แอปเพลงอื่นไม่ถูกหยุด) และไม่มีเครื่องไหนเริ่มเล่นเอง ถ้าขึ้นว่าต่อคอมไม่ได้ทั้งที่คอมเปิดอยู่ ให้เช็ค **System Settings → Privacy & Security → Local Network** บน Mac และ IP ของคอมซึ่งอาจเปลี่ยนได้

notch บนคอมใช้ได้เหมือนเดิม เครื่องที่ไม่เคยกดอนุญาตจะสั่งเพลงไม่ได้ เลิกใช้เมื่อไหร่ให้ตั้ง Hostname กลับเป็น `127.0.0.1` แล้วรัน `Remove-NetFirewallRule -DisplayName "notch-music"`

## ทำงานหลายเครื่อง

`main` คือตัวหลักที่ทุกเครื่องใช้ตรงกัน งานใหม่แยกเป็น branch แล้วรวมกลับเข้า `main` ผ่าน pull request เสร็จแล้วลบ branch นั้นทิ้ง

ก่อนเริ่มงานในเครื่องไหน ให้ดึงของล่าสุดก่อน

```bash
git switch main
git pull --ff-only
```

ส่งโค้ดข้ามเครื่องผ่าน GitHub เท่านั้น ไม่ก๊อปโฟลเดอร์ไปมา

## ดึงอัปเดตจากต้นทาง

commit งานของตัวเองให้เรียบร้อยก่อน แล้วรันทีละตัว จากนั้น build ใหม่

```bash
git subtree pull --squash --prefix=boring.notch https://github.com/TheBoredTeam/boring.notch.git main
git subtree pull --squash --prefix=pear-desktop https://github.com/pear-devs/pear-desktop.git <tag ของรุ่นใหม่ เช่น v3.13.0>
```

ถ้าต้นทางแก้ `MediaRemoteAdapter.framework` git จะแจ้ง conflict ให้บีบตัวใหม่เป็น zip แทนตัวเดิม แล้วลบโฟลเดอร์ framework ออก

ต้องใส่ `--squash` ทุกครั้ง และดึงจากต้นทางโดยตรง ไม่ใช่จาก fork ไม่งั้นส่วนที่แก้เพิ่มอาจหายหรือชนกัน

## ใบอนุญาต

Boring Notch เป็น GPL-3.0 และ pear-desktop เป็น MIT ใบอนุญาตเต็มอยู่ในโฟลเดอร์ของแต่ละตัว และในโฟลเดอร์ `licenses` ของไฟล์ zip
