<img src="docs/images/hero.webp" width="100%" alt="Selenotch: แคปซูลเล็กที่ขอบบนของจอกางออกเป็นหน้าเพลง มีเนื้อเพลงกับคำแปลไทย และแมวกับหมาเล่นหิมะอยู่ข้างล่าง">

# Selenotch

**Moonlight for your notch** · YouTube Music ใน notch ของ Mac และ Windows

ชี้เมาส์ที่ขอบบนของจอ แล้วคิวเพลง เนื้อเพลง แอป และแท็บที่เปิดอยู่จะกางลงมาให้กด ไม่ต้องสลับหน้าต่าง ข้างล่างมีแมวกับหมาที่เล่นกันไปตามเดือน ชื่อมาจาก Selene เทพีดวงจันทร์ของกรีก รวมกับ notch

ใช้ได้กับ Mac ชิป Apple (macOS 14 ขึ้นไป) และ Windows 11 (รุ่นทดลอง)

**[ติดตั้งบน Mac](#ติดตั้ง)** · [ติดตั้งบน Windows](#windows-รุ่นทดลอง) · [ให้ Mac สั่งเพลงที่คอม](#เปิดให้-mac-สั่งเพลงที่คอม) · [build เอง](#แก้โค้ดและ-build-เอง) · [เครดิต](#เครดิตและใบอนุญาต)

## ทำอะไรได้บ้าง

<table>
<tr>
<td width="50%" valign="top"><img src="docs/images/lyrics.webp" alt="หน้าเพลงที่มีเนื้อเพลงภาษาอังกฤษและคำแปลไทยอยู่ข้างล่าง"><br><b>เนื้อเพลงและซับ</b><br>ขึ้นตามจังหวะเพลง มีคำแปลไทยอยู่บรรทัดล่าง ปิดหรือเปิดด้วยปุ่ม CC</td>
<td width="50%" valign="top"><img src="docs/images/queue.webp" alt="รายการเพลงในคิว เพลงที่เล่นอยู่มีแถบสี"><br><b>คิว ค้นหา และฟังอีกครั้ง</b><br>กดเล่นเพลงไหนในคิวก็ได้ หาเพลงใหม่ เปิดเพลย์ลิสต์เดิม หรือดูเพลงยอดนิยมของศิลปิน</td>
</tr>
<tr>
<td valign="top"><img src="docs/images/apps.webp" alt="แถวไอคอนแอป ชี้ที่เบราว์เซอร์แล้วขึ้นรายชื่อแท็บให้เลือก"><br><b>แอป หน้าต่าง และแท็บ</b><br>ชี้ที่แอปที่เปิดอยู่เพื่อเลือกหน้าต่าง ถ้าเป็นเบราว์เซอร์จะเลือกแท็บได้เลย</td>
<td valign="top"><img src="docs/images/mixer.webp" alt="แถบปรับเสียงแยกของแต่ละแอป"><br><b>เสียงแยกแต่ละแอป</b> (Windows)<br>ลดเสียงเกมแต่เพิ่มเสียงแชตได้จาก notch</td>
</tr>
</table>

### โควตา AI เหลือเท่าไหร่

หน้านี้มีเฉพาะบน Mac บอกว่า Claude, Codex, Gemini และ Antigravity ใช้ไปหรือเหลือเท่าไหร่ และรีเซ็ตเมื่อไหร่ ข้างล่างเป็นจำนวน token รายวัน โมเดลที่ใช้มากที่สุด และราคาโดยประมาณเมื่อเทียบกับการจ่ายผ่าน API ต้องติดตั้ง [CodexBar](https://github.com/steipete/CodexBar) ไว้ด้วย เพราะ notch อ่านตัวเลขจากแอปนั้น

<img src="docs/images/usage.webp" width="100%" alt="หน้าโควตา AI มีการ์ดของ Claude, Codex, Gemini และ Antigravity พร้อมกราฟ token รายวัน">

### แมวกับหมาประจำ notch

ฉากเปลี่ยนเองตามเดือน และมีท่าเล่นวันละแบบ พอเหนื่อยก็กลับไปพักในคอนโดแมวกับบ้านหมา คืนส่งท้ายปีทั้งคู่จะออกมานับถอยหลังด้วยกัน

<img src="docs/images/seasons.webp" width="100%" alt="แมวส้มกับหมาขาวน้ำตาลเล่นกันในฉากของทั้ง 12 เดือน เช่น เล่นน้ำสงกรานต์ ลอยกระทง และปั้นตุ๊กตาหิมะ">

<sub>รูปทั้งหมดวาดตามหน้าตาของแอป เพลง แอป และตัวเลขในรูปเป็นของสมมติ ส่วนแมวกับหมามาจากโค้ดตัวเดียวกับในแอป</sub>

### เครื่องไหนมีอะไร

| | Mac รุ่นที่โหลดได้ (v1.2.0) | Mac จากโค้ดล่าสุด | Windows (รุ่นทดลอง) |
|---|---|---|---|
| เพลงที่เล่นอยู่ คิว ค้นหา ฟังอีกครั้ง ศิลปิน | มี | มี | มี |
| ปรับความสว่างแยกแต่ละจอ | มี | มี | |
| ฝากไฟล์ไว้ใน notch | มี | มี | |
| หน้าเปิดแอป และ 6 แอปล่าสุด | | มี | มี |
| เลือกหน้าต่างและแท็บของแอปที่เปิดอยู่ | | มี | มี |
| ซับวิดีโอและเนื้อเพลง | | มี พร้อมคำแปลไทย | มี พร้อมคำแปลไทย |
| แมวกับหมา | | มี | มี |
| ให้ Mac สั่งเพลงที่คอม | | มี | มี |
| โควตา AI | | มี | |
| เสียงแยกแต่ละแอป | | | มี |

ช่อง "โค้ดล่าสุด" ต้อง [build เอง](#แก้โค้ดและ-build-เอง) จนกว่าจะมีรุ่นใหม่ในหน้า Releases

## ติดตั้ง

สำหรับ Mac ชิป Apple (M1 ขึ้นไป) และ macOS 14 ขึ้นไป โหลดครั้งเดียวได้สองแอปที่ทำงานคู่กัน คือ notch กับ YouTube Music ในรุ่น v1.2.0 แอป notch ยังใช้ชื่อเดิมว่า **Boring Notch** รุ่นถัดไปและตัวที่ build เองจะชื่อ **Selenotch**

- **แบบ DMG (ตั้งแต่รุ่นถัดไป):** โหลด `selenotch-arm64.dmg` จากหน้า [Releases](https://github.com/Micosz/selenotch/releases/latest) เปิดไฟล์แล้วลากทั้ง **Selenotch** และ **YouTube Music** ลงโฟลเดอร์ **Applications** ได้เลย
- **แบบ zip:**
  1. โหลดไฟล์ zip จากหน้า [Releases](https://github.com/Micosz/selenotch/releases/latest) แล้วแตกไฟล์
  2. เปิด Terminal พิมพ์ `bash ` (เว้นวรรคท้าย) ลากไฟล์ `install.sh` มาวาง แล้วกด Return

ถ้ามีสองแอปนี้อยู่แล้ว ตัวเดิมจะถูกย้ายไปถังขยะ ไม่ได้ลบทิ้ง (สำหรับแบบ zip)

### เปิดครั้งแรก

> [!IMPORTANT]
> แอปไม่ได้เซ็นกับ Apple ครั้งแรก macOS จะไม่ยอมเปิด ให้ลองเปิดแอปหนึ่งครั้ง แล้วไปที่ **System Settings → Privacy & Security** กด **Open Anyway** ทำทีละแอป ถ้าไม่สบายใจ อ่านโค้ดแล้ว [build เอง](#แก้โค้ดและ-build-เอง)ได้

1. เปิด **YouTube Music** แล้วล็อกอิน
2. ที่เมนู **Plugins → API Server** กดเปิดใช้ และตั้ง Hostname เป็น `127.0.0.1` เพื่อให้เข้าถึงได้เฉพาะจากเครื่องตัวเอง
3. เปิด **Boring Notch** (หรือ **Selenotch**) เลื่อนเมาส์ไปที่ notch เมื่อ YouTube Music ถามว่าจะให้ชื่อที่ขึ้นต้นด้วย `boringNotch-` (หรือ `selenotch-`) ตามด้วยชื่อเครื่องเชื่อมต่อไหม ให้กดอนุญาต

### ตั้งค่าเพิ่ม (โค้ดล่าสุดเท่านั้น)

ข้ามข้อไหนไปก็ได้ จะหายไปเฉพาะความสามารถนั้น

- **เลือกหน้าต่างและแท็บ** ครั้งแรกที่ชี้เบราว์เซอร์ในหน้าแอป macOS จะขอสิทธิ์ ให้เปิดให้ Selenotch ใน **System Settings → Privacy & Security → Accessibility** (macOS 27.3 ขึ้นไปใช้ชื่อ **System & App Protection Override**)
- **คำแปลไทย** ต้องใช้ macOS 15 ขึ้นไป ครั้งแรก macOS จะขอโหลดภาษา ให้กดโหลด เนื้อเพลงมาจาก [LRCLIB](https://lrclib.net) จึงมีไม่ครบทุกเพลง
- **โควตา AI** ติดตั้ง [CodexBar](https://github.com/steipete/CodexBar) ด้วย `brew install --cask codexbar` แล้วเปิดใช้บริการ AI ที่ต้องการในแอปนั้น

<details>
<summary><b>วิธีใช้และทิปบน Mac</b></summary>

- ปุ่มด้านบนเรียงจากซ้ายคือ ฝากไฟล์ ความสว่าง โควตา AI แอป และหน้าแรก ปิดหน้าที่ไม่ใช้ได้ใน **Settings → Features**
- หน้าแอปเรียงตาม Dock ลากแอปออกจากโฟลเดอร์มาวางในแถวเพื่อปักหมุด แอปจะไปอยู่ใน Dock จริงด้วย และ Dock จะรีสตาร์ตหนึ่งครั้ง
- กดเพลย์ลิสต์ในฟังอีกครั้งเพื่อดูรายชื่อเพลงก่อน (แสดง 100 เพลงแรก) แล้วเลือกเพลง หรือกด **เล่นทั้งหมด**
- ตอนดูวิดีโอในเบราว์เซอร์ notch จะหาปกโดยส่งชื่อวิดีโอกับชื่อช่องไปค้นใน YouTube

</details>

### อัปเดต

โหลดรุ่นใหม่จากหน้า [Releases](https://github.com/Micosz/selenotch/releases/latest) แล้วรัน `install.sh` ทับได้เลย อย่าโหลดตัวต้นฉบับมาทับ YouTube Music แจ้งตามรุ่นของต้นฉบับ จึงอาจแจ้งก่อนที่หน้านั้นจะมีรุ่นใหม่

## Windows (รุ่นทดลอง)

notch สำหรับ Windows 11 เขียนใหม่ด้วย C# (WPF) โดยใช้ดีไซน์ของฝั่ง Mac ยังไม่มีไฟล์ให้โหลด ต้องมี [Git](https://git-scm.com/download/win) และ [.NET SDK 10](https://dotnet.microsoft.com/download) ขึ้นไป แล้วรันใน PowerShell

```powershell
git clone https://github.com/Micosz/selenotch.git
cd selenotch
dotnet run --project windows -c Release
```

จากนั้นต่อกับ YouTube Music

1. เพลงที่เล่นอยู่มาจาก Windows เอง ใช้ได้กับทุกแอปโดยไม่ต้องตั้งค่า ส่วนคิวกับค้นหาต้องมีแอป YouTube Music ([pear-desktop](https://github.com/pear-devs/pear-desktop/releases)) และถ้าอยากได้ฟังอีกครั้งกับหน้าศิลปิน ให้ build ตัวใน repo นี้
2. ใน YouTube Music เปิด **Plugins → API Server** ตั้ง Hostname เป็น `127.0.0.1` และ Port เป็น `26538`
3. กด **เชื่อมต่อ** ใน notch

<details>
<summary><b>build YouTube Music บน Windows</b></summary>

ต้องมี Node.js 22 ขึ้นไป แอปที่ได้จะอยู่ที่ `pear-desktop\pack\win-unpacked` พิมพ์ `npx.cmd` ให้ครบ เพราะ PowerShell ที่ยังไม่เคยตั้งค่าจะไม่ยอมให้รัน `npx` เฉย ๆ

```powershell
cd pear-desktop
npx.cmd pnpm@12 install
npx.cmd pnpm@12 build
npx.cmd pnpm@12 exec electron-builder --win dir:x64 -p never
```

</details>

<details>
<summary><b>วิธีใช้และทิป</b></summary>

**เพลง**
- กดเพลย์ลิสต์หรืออัลบั้มในฟังอีกครั้งเพื่อดูรายชื่อเพลงก่อน แล้วเลือกเล่นจากเพลงไหนก็ได้ (แสดง 100 เพลงแรก)
- คลิกขวาที่เพลงในคิวเพื่อลบออก
- ชี้รูปลำโพงข้างปุ่มเล่นเพื่อปรับเสียงของ YouTube Music ลากเส้นหรือหมุนล้อเมาส์ก็ได้ กดลำโพงเพื่อปิดเสียง
- ไอคอนที่สามด้านบนปรับเสียงแยกแต่ละแอป แอปจะขึ้นเมื่อเริ่มใช้เสียง

**แอป**
- หน้าแอปแสดงทุกแอปใน Start menu รวมแอปจาก Store ถ้าขาดตัวไหน กด + ท้ายแถวเพื่อเพิ่ม
- ลากไอคอนเพื่อเรียงใหม่ ลากไปทับอีกแอปเพื่อทำโฟลเดอร์ คลิกขวาที่โฟลเดอร์เพื่อเปลี่ยนชื่อ
- กดไอคอนเพื่อเปิดแอปหรือดึงขึ้นมาข้างหน้า กดอีกทีเพื่อพับ ถ้าเปิดไว้หลายหน้าต่างจะมีรายชื่อให้เลือก
- ชี้ไอคอนของเบราว์เซอร์ที่เปิดอยู่เพื่อเลือกแท็บ
- ชี้ไอคอนของแอปที่เปิดอยู่ แล้วกด × เพื่อปิด

**แคปซูล**
- ขึ้นทุกจอที่ต่ออยู่ และขยายโชว์ชื่อเพลงชั่วครู่เมื่อเปลี่ยนเพลง
- เมื่อไม่มีหน้าต่างเต็มจอ แคปซูลจะใหญ่ขึ้นและบอกชื่อเพลง เวลา และเล่นถึงไหนแล้ว ถ้ามีจะหดเหลือปกกับคลื่นเสียง
- อยู่บนจอตลอด ยกเว้นเกมที่ตั้งเป็น Exclusive Fullscreen
- ตอนเล่นเกมหรือดูวิดีโอเต็มจอ แคปซูลยังโชว์แต่ไม่กาง และเมาส์กดทะลุถึงเกม กด Ctrl ค้างแล้วชี้เพื่อกาง
- คลิกขวาที่แคปซูลเพื่อปิดแอป อยากให้เปิดเองพร้อม Windows ให้ใส่ทางลัดของ `windows\bin\Release\net10.0-windows10.0.19041.0\NotchMusic.exe` (ไฟล์ยังใช้ชื่อเดิม) ในโฟลเดอร์ `shell:startup`

</details>

## เปิดให้ Mac สั่งเพลงที่คอม

notch บน Mac เลือกได้ว่าจะให้เพลงดังที่ Mac หรือที่คอม Windows ในเน็ตบ้านเดียวกัน ทั้งสองเครื่องต้องใช้ YouTube Music และ notch จาก repo นี้รุ่นเดียวกัน

ที่คอม

1. ใน **Settings → Network & internet** ของ Windows ตั้งเน็ตบ้านเป็น **Private network**
2. เปิด PowerShell แบบ Run as administrator แล้วเปิด port ให้เฉพาะเครื่องในเน็ตบ้าน

   ```powershell
   New-NetFirewallRule -DisplayName "notch-music" -Direction Inbound -Action Allow -Protocol TCP -LocalPort 26538 -Profile Private -RemoteAddress LocalSubnet
   ```

3. ใน YouTube Music เปิด **Plugins → API Server** ตั้ง Hostname เป็น `0.0.0.0` และ **Authorization strategy** เป็น **Authorize at first request** เท่านั้น ถ้า Windows ถามเรื่อง firewall ให้เลือกเฉพาะ Private

ที่ Mac

1. ใน **Settings → Features** ของ Selenotch ใส่ชื่อหรือ IP ของคอม (ดู IP ได้จากคำสั่ง `ipconfig` ที่คอม) แล้วกดบันทึก
2. เปิด notch กดปุ่มรูปแล็ปท็อปมุมขวาบน เมื่อ macOS ถามเรื่องเครือข่ายในบ้านให้อนุญาต แล้วไปกดอนุญาตที่คอมหนึ่งครั้ง

ปุ่มเป็นรูปจอเมื่อกำลังคุมคอม กดซ้ำเพื่อกลับมาเล่นที่ Mac สลับแล้ว YouTube Music ของอีกเครื่องจะหยุด (แอปเพลงอื่นไม่ถูกหยุด) และไม่มีเครื่องไหนเริ่มเล่นเอง ถ้าขึ้นว่าต่อคอมไม่ได้ทั้งที่คอมเปิดอยู่ ให้เช็ค **System Settings → Privacy & Security → Local Network** บน Mac และ IP ของคอมซึ่งอาจเปลี่ยนได้

notch บนคอมใช้ได้เหมือนเดิม เครื่องที่ไม่เคยกดอนุญาตจะสั่งเพลงไม่ได้ เลิกใช้เมื่อไหร่ให้ตั้ง Hostname กลับเป็น `127.0.0.1` แล้วรัน `Remove-NetFirewallRule -DisplayName "notch-music"`

## แก้โค้ดและ build เอง

| โฟลเดอร์ | แอป | ภาษา |
|---|---|---|
| [`boring.notch`](boring.notch) | notch บน Mac | Swift |
| [`pear-desktop`](pear-desktop) | YouTube Music | TypeScript |
| [`windows`](windows) | notch บน Windows | C# |

โครงสร้างของทั้ง repo

```text
selenotch
├── boring.notch   Selenotch บน Mac (Swift, ดึงต้นทางผ่าน git subtree)
├── pear-desktop   YouTube Music (TypeScript / Electron, ดึงต้นทางผ่าน git subtree)
├── windows        Selenotch บน Windows (C# / WPF)
│   ├── Notch      หน้าต่าง notch และหน้าต่าง ๆ ข้างใน
│   ├── Music      เพลงที่เล่นอยู่ คิว ปก ซับ และเนื้อเพลง
│   ├── Apps       หน้าแอป หน้าต่างและแท็บที่เปิดอยู่
│   ├── Pets       แมวกับหมา
│   ├── Controls   แอนิเมชันและชิ้นส่วนที่ใช้ร่วมกัน
│   ├── System     ส่วนที่คุยกับ Windows และไฟล์ที่จำค่าไว้
│   └── checks     ตัวเช็ก
├── docs/images    รูปประกอบใน README
├── build.sh       สคริปต์ build แอปฝั่ง Mac ทั้งคู่เป็นไฟล์ zip
└── install.sh     สคริปต์ติดตั้งแอปฝั่ง Mac
```

ฝั่ง Mac ต้องมี Xcode (ลองแล้วกับ 26.6) และ Node.js 22 ขึ้นไป คำสั่งสุดท้ายติดตั้งแอปที่เพิ่ง build แทนตัวเดิมในเครื่อง

```bash
git clone https://github.com/Micosz/selenotch.git
cd selenotch
./build.sh
bash ~/Library/Caches/notch-music/dist/selenotch/install.sh
```

<details>
<summary><b>เรื่องที่ควรรู้เวลาแก้โค้ด</b></summary>

- ไฟล์ที่ได้จากการ build ทั้งหมดอยู่ที่ `~/Library/Caches/notch-music` ไม่ได้อยู่ใน repo จึงวาง repo ไว้ใน Google Drive ได้ และลบโฟลเดอร์นั้นเมื่อไหร่ก็ได้ถ้าอยากได้พื้นที่คืน
- macOS จำสิทธิ์ Accessibility ตามลายเซ็นของแอป build ใหม่แล้วสิทธิ์จึงหาย ถ้าไม่อยากกดใหม่ทุกครั้ง ให้สร้าง certificate แบบ Code Signing ชื่อ `Notch Music Local` ใน Keychain Access แล้ว `build.sh` จะใช้เอง
- `MediaRemoteAdapter.framework` เก็บเป็น zip เพราะ Google Drive ทำ symlink ข้างในพัง Xcode จะแตกไฟล์ให้เองตอน build
- `main` คือตัวหลักที่ทุกเครื่องใช้ตรงกัน งานใหม่แยกเป็น branch แล้วรวมกลับผ่าน pull request ก่อนเริ่มงานให้ดึงของล่าสุดด้วย `git switch main` แล้ว `git pull --ff-only`
- ส่งโค้ดข้ามเครื่องผ่าน GitHub เท่านั้น ไม่ก๊อปโฟลเดอร์ไปมา
- ออกรุ่นใหม่: สร้าง tag รูปแบบ `v*` แล้ว push (เช่น `git tag v1.3.0 && git push origin v1.3.0`) GitHub Actions จะ build แอปและสร้าง **Draft Release** พร้อมไฟล์ zip และ SHA-256 ไว้ให้ตรวจและกด Publish เอง

</details>

<details>
<summary><b>ดึงอัปเดตจากต้นทาง</b></summary>

commit งานของตัวเองให้เรียบร้อยก่อน แล้วรันทีละตัว จากนั้น build ใหม่

```bash
git subtree pull --squash --prefix=boring.notch https://github.com/TheBoredTeam/boring.notch.git main
git subtree pull --squash --prefix=pear-desktop https://github.com/pear-devs/pear-desktop.git <tag ของรุ่นใหม่ เช่น v3.13.0>
```

ถ้าต้นทางแก้ `MediaRemoteAdapter.framework` git จะแจ้ง conflict ให้บีบตัวใหม่เป็น zip แทนตัวเดิม แล้วลบโฟลเดอร์ framework ออก

ต้องใส่ `--squash` ทุกครั้ง และดึงจากต้นทางโดยตรง ไม่ใช่จาก fork ไม่งั้นส่วนที่แก้เพิ่มอาจหายหรือชนกัน

</details>

## เครดิตและใบอนุญาต

โปรเจกต์นี้ต่อยอดจากงานโอเพนซอร์สสองตัว ขอบคุณทีมที่ทำต้นฉบับไว้ดีมาก

| ส่วน | ต้นฉบับ | ใบอนุญาต | ที่เปลี่ยนใน repo นี้ |
|---|---|---|---|
| `boring.notch` | [Boring Notch](https://github.com/TheBoredTeam/boring.notch) โดย TheBoredTeam | [GPL-3.0](boring.notch/LICENSE) | แก้ตั้งแต่ธันวาคม 2026: ชื่อและโลโก้ คิวและหน้าเพลง หน้าแอป ความสว่าง โควตา AI ซับและเนื้อเพลง animation แมวกับหมา และสั่งเพลงที่คอม |
| `pear-desktop` | [pear-desktop](https://github.com/pear-devs/pear-desktop) โดย th-ch และผู้ร่วมพัฒนา | [MIT](pear-desktop/license) | แก้ตั้งแต่ธันวาคม 2026: เพิ่มทางให้ notch อ่านหน้าเพลงและซับ และตัดส่วนที่ไม่ใช้ |
| `windows` | เขียนใหม่ใน repo นี้ ใช้ดีไซน์ตาม Boring Notch | [GPL-3.0](windows/LICENSE) | |

ไลบรารีอื่นที่ Boring Notch ใช้อยู่ใน [THIRD_PARTY_LICENSES](boring.notch/THIRD_PARTY_LICENSES) ในไฟล์ zip ก็มีใบอนุญาตครบในโฟลเดอร์ `licenses`

โปรเจกต์นี้ไม่ใช่ของทางการ และไม่เกี่ยวข้องกับ Google, YouTube หรือทีมต้นฉบับทั้งสอง YouTube Music เป็นเครื่องหมายการค้าของ Google เจอปัญหาให้แจ้งที่ [Issues ของ repo นี้](https://github.com/Micosz/selenotch/issues) ไม่ต้องแจ้งทีมต้นฉบับ

<img src="docs/images/nap.webp" width="100%" alt="แมวกับหมานอนหลับ">

<sub>**English:** Selenotch (Selene, the Greek moon goddess, plus notch) puts the YouTube Music queue, search, synced lyrics, your open apps and browser tabs in the Mac notch, with an experimental version for Windows 11. It is built on modified versions of Boring Notch (GPL-3.0) and pear-desktop (MIT). On an Apple silicon Mac, download the zip from [Releases](https://github.com/Micosz/selenotch/releases/latest), unzip it and run `bash install.sh`. That release (v1.2.0) is older and still calls the notch app Boring Notch: lyrics, apps and tabs need a build from source for now. Unofficial, and not affiliated with Google or either original project.</sub>
