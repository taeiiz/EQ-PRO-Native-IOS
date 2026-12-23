# EQ Pro Native iOS — Native Port (Work in Progress) • รุ่น L/R DSP

โครงการ Native SwiftUI สำหรับ iPhone อ้างอิงโมดูลและพฤติกรรมจาก TDK PULSE EQ 4.6 FC โดยใช้ AVFoundation / AVAudioEngine และ Accelerate ไม่ฝังเว็บหรือใช้ WKWebView เป็นแกนหลัก

## ฟังก์ชันที่มีโค้ดเชื่อมกับระบบเสียงในชุดปัจจุบัน

- **PLAYER:** เลือกไฟล์จาก Files, เล่น/หยุดชั่วคราว/หยุด/Seek/วนซ้ำ, เวลาเล่นอิง player render clock; decoder ขึ้นกับ AVFoundation
- **MIX / EQ:** Graphic EQ 31 ฟิลเตอร์จริง เลือกแสดง 10/31 แบนด์, ±12 dB, bypass, Master Gain, Flat และ Quick Mix Presets (Bass Tight, Vocal Clear, Comfort, Bass -6)
- **DSP ON/OFF:** bypass Graphic EQ, Parametric EQ และ Crossover; Dynamics คงสถานะการทำงานตามสวิตช์ของตัวเอง
- **STUDIO:** HPF/LPF, Dynamics Processor, Threshold, Headroom, Trim, Smart EQ เก็บสเปกตรัม 6 วินาทีแล้วเฉลี่ย 60 ช่วงตัวอย่าง และ Stream Check RMS
- **RTA:** FFT 8192 ผ่าน Accelerate, 64 แถบลอการิทึม, Peak Hold, Average smoothing, Clear Peak
- **PRE / POST:** FFT จาก Audio Tap หลัง Graphic EQ และ Main Mixer พร้อม Peak Hold / Average
- **SIGNAL:** Sine และ Pink Noise จาก AVAudioSourceNode ปรับความถี่/ระดับเสียง
- **EQ L/R / STEREO FIELD:** Output RMS, Peak, Stereo Correlation และ FFT แยก L/R จากแต่ละช่องเอาต์พุตจริง (หากเป็นโมโนจะแสดงข้อมูลเดียวกันทั้งสองกราฟ); ยังไม่ใช่ EQ ซ้าย/ขวาแบบแยกอิสระ
- **PARAM:** P1–P4 ปรับ Frequency / Gain / Q ผ่าน AVAudioUnitEQ
- **SAVED:** Full-DSP Presets ใน UserDefaults, ลบ, JSON import/export
- **CONSOLE:** แสดงสถานะ Signal Chain และมิเตอร์
- **XOVER:** HPF/LPF แบบ Linkwitz–Riley 4th order จากโมดูล DSP (ดูหัวข้อด้านล่าง) ยังไม่มี phase alignment ที่ผ่านการวัด
- **MIC LAB:** Mic permission, RMS, 31-point spectrum, เลือกโหมดวิเคราะห์ Stereo/Mono/Side/Left/Right, เก็บ Reference 6 วินาที, วิเคราะห์ Source 6 วินาที, ปรับ Match Strength และใช้ correction จำกัด ±4 dB; ไม่มีเสียงไมค์ออกลำโพง
- **TUNE LAB:** Scene A/B บันทึก/เรียก Graphic EQ, Parametric EQ, Crossover, Dynamics และ Gain

## รายการจากเว็บต้นแบบที่ยังต้องพัฒนา หรือ iOS ไม่อนุญาต

| ฟังก์ชันต้นแบบ | สถานะใน Native iOS |
|---|---|
| EQ L/R แยกอิสระ 31/10 แบนด์, LINK, L→R, R→L | มีโค้ดแล้วทั้ง Graphic EQ และ Parametric EQ (รอบนี้) ยังไม่ได้ build/ทดสอบบนเครื่องจริง |
| PARAM response curve แบบลากจุด | ยังไม่ทำ; มี slider ควบคุม P1–P4 |
| Linkwitz–Riley LR4 พร้อม phase/polarity | มีโค้ด LR4 และสวิตช์กลับขั้ว L/R แล้ว (รอบนี้) ยังไม่ได้วัด phase หรือทดสอบบนเครื่องจริง |
| 6 OUT และเลือกผังช่อง | ยังไม่ทำ; ต้องตรวจ hardware route และ map ช่องจริง |
| MIC live monitor modes | มีเฉพาะการเลือกช่องเพื่อวิเคราะห์; ไม่ส่งไมค์ออกลำโพงเพื่อหลีกเลี่ยง feedback |
| QR create / scan / import | ยังไม่ทำ; ใช้ JSON share/import แทน |
| Cloud preset / รหัสแชร์ | ยังไม่ทำ; มีคลังภายในเครื่องและ JSON |
| Super DSP / Auto Trim ตาม envelope | ยังไม่ทำ; มี Trim แบบปรับเอง |
| Stream label | มีตัวเลือก label เพื่อบันทึกผล Stream Check; ไม่ได้ตรวจจับบริการเพลงอัตโนมัติ |
| EQ แอปอื่น / Spotify / YouTube Music / YouTube app / Floating EQ / System EQ | ไม่สามารถทำ EQ ครอบคลุมแอปอื่นบน iOS ผ่านแอปทั่วไปได้ |
| รับเสียงจาก Browser Tab แบบแชร์แท็บ | ยังไม่ทำ; ต้องพัฒนาเส้นทางรับเสียงที่ iOS รองรับและตรวจสิทธิ์/ข้อจำกัดจริง |

## ข้อจำกัดแพลตฟอร์ม

- iOS ไม่อนุญาตให้แอปทั่วไปดักหรือปรับเสียง Spotify, YouTube Music หรือแอปอื่นทั่วทั้งระบบโดยตรง
- 6 OUT ใช้ได้เฉพาะเมื่ออุปกรณ์เสียงภายนอกและ route รองรับ พร้อมการตรวจ channel map; ไม่รับประกันบน iPhone
- การเลือกนามสกุลไฟล์ไม่ได้รับประกัน codec; ไม่มี external decoder สำหรับ FLAC/OGG/OPUS/WMA/APE/DSD ในรุ่นนี้
- MIC LAB ต้องได้รับสิทธิ์ไมโครโฟน ค่าที่อ่านเป็น dBFS โดยประมาณ ไม่ใช่ dB SPL ที่สอบเทียบ

## Build

GitHub Actions workflow: `.github/workflows/ios-unsigned-ipa.yml`

ต้องให้ macOS runner ที่มี Xcode สร้างโปรเจกต์ผ่าน XcodeGen แล้ว build ด้วย Xcode ก่อนแพ็กเป็น unsigned IPA

**สถานะการตรวจสอบ:** ตรวจ Swift syntax ด้วย `swiftc -frontend -parse` ผ่านในสภาพแวดล้อมนี้ แต่ไม่มี Xcode/iOS SDK จึงยังไม่ได้ทำ semantic iOS build, ไม่ได้ทดสอบเสียงบน iPhone และยังไม่มี IPA ที่ยืนยันว่าติดตั้งได้


## ปรับปรุงการนำเข้าไฟล์เสียง (รุ่นนี้)
- ย้ายการคัดลอกไฟล์จาก Files ไปทำงานบน background task เพื่อลดการค้างของหน้าจอระหว่างนำเข้าไฟล์ขนาดใหญ่
- เก็บไฟล์ไว้ในโฟลเดอร์ `Documents/ImportedAudio` และไม่เขียนทับไฟล์เดิมเมื่อชื่อซ้ำ โดยเติมรหัสเฉพาะ
- ตรวจเปิดไฟล์ใหม่ให้สำเร็จก่อนสลับจากเพลงเดิม ลดโอกาสที่ไฟล์เดิมจะหายเมื่อเลือกไฟล์ใหม่ที่ไม่รองรับ
- แสดงสถานะกำลังนำเข้าและปิดปุ่มนำเข้าซ้ำระหว่างทำงาน
- การเล่นยังใช้ `AVAudioFile` + `AVAudioPlayerNode` แบบอ่านเป็นสตรีม ไม่โหลด PCM ทั้งเพลงเข้า RAM ด้วยตนเอง

ข้อจำกัดการตรวจสอบ: ตรวจ Swift syntax ได้ แต่ยังไม่ได้ทำ Xcode/iOS SDK build หรือวัด CPU/RAM และทดสอบการเล่นบนอุปกรณ์จริง

## ปรับลดภาระ RTA/FFT (รุ่นนี้)
- จำกัดการคำนวณ FFT และการส่งค่ามิเตอร์จาก Main Mixer ไม่เกิน 12 ครั้งต่อวินาที โดยใช้ตัวคุมอัตราที่ thread-safe
- ลดจำนวนงานวิเคราะห์และ MainActor tasks ที่เกิดจาก audio tap; ไม่เปลี่ยนเส้นทางเสียง DSP หรือความถี่การประมวลผลเสียงหลัก
- การจำกัดอัตรานี้ใช้เฉพาะภาพแสดงผล RTA จึงอาจทำให้กราฟอัปเดตช้าลงเล็กน้อย แต่ไม่ควรลดคุณภาพเสียงที่เล่น
- ยังต้องวัด CPU/RAM และตรวจ latency บน iPhone จริงก่อนรับรองผลด้านประสิทธิภาพ


## รุ่นนี้: รวม DSP แยก L/R เข้าแอปหลัก

โค้ดจาก EQPro-DSP-Unified v0.4 ถูกคัดลอกไว้ใน `EQPro/DSP/` และต่อเข้ากับ AVAudioEngine ผ่านโหนดใหม่ `EQPro/StereoDSPUnit.swift`
(AUAudioUnit ในแอป ลงทะเบียนครั้งเดียวแล้วสร้างด้วย `AVAudioUnitEffect`)

โซ่เสียง: `Player/Signal → Mixer → StereoDSP (Graphic EQ L/R → Parametric → LR4 HPF → LR4 LPF → Gain) → Dynamics → Main Mixer`

- แทนที่ `AVAudioUnitEQ` ทั้ง 3 ตัว (Graphic, Parametric, Crossover) ด้วยโหนดเดียว; Dynamics ยังเป็น `AVAudioUnitDynamicsProcessor`
- **Graphic EQ:** LINK L/R, เลือกแก้ L หรือ R, COPY L→R / R→L (แท็บ MIX/EQ และ EQ L/R); Undo/Redo เก็บทั้งสองช่อง
- **Scene/Preset:** เก็บค่าช่องขวาและสถานะ LINK เพิ่ม (ฟิลด์ optional จึงยังโหลด preset/scene เก่าได้ และจะเป็นโหมด LINK)
- **XOVER:** LR4 จริง (Butterworth Q=0.7071 ซ้อนสองชั้น) พร้อมสวิตช์ Ø INVERT L/R ที่เอาต์พุต
- **Fallback:** ถ้าโหนด DSP เริ่มไม่สำเร็จ แอปจะแจ้งข้อความและเล่นเสียงโดยไม่มี EQ แทนการแครช
- **Threading:** UI ส่งคำสั่งเข้า mailbox; ค่า DSP ถูกแก้บน render thread เท่านั้น (try-lock ไม่รอ)

### สิ่งที่เปลี่ยนจากรุ่นก่อน (ฟังด้วยหูเพื่อตรวจ)
- Graphic EQ เดิมใช้ bandwidth 1 octave ต่อแบนด์; รุ่นนี้ใช้ Q = 4.318 (ประมาณ 1/3 octave) ตามโมดูล DSP เสียงจะแคบและซ้อนกันน้อยลง
- ในโค้ด DSP ที่คัดลอกมา แก้ 2 จุดเล็กน้อย: ไม่ล้าง filter state เมื่อขยับ slider (ลดเสียงคลิก) และขยายขอบความถี่ crossover สูงสุดจาก 0.20 เป็น 0.45 ของ sample rate เพื่อให้ LPF 20 kHz ใช้ได้
- PRE tap ย้ายไปอยู่หลังโมดูล DSP ทั้งหมด (เดิมอยู่หลัง Graphic EQ)

### ข้อจำกัดและสถานะการตรวจสอบ
- **ยังไม่ได้คอมไพล์เลย:** สภาพแวดล้อมที่สร้างไฟล์นี้ไม่มี Swift/Xcode จึงไม่ได้ตรวจแม้แต่ syntax ต้อง build ผ่าน GitHub Actions หรือ Xcode ก่อน อาจมี compile error ที่ต้องแก้
- ยังไม่ได้ทดสอบเสียงบน iPhone จริง ยังไม่ได้ยืนยันว่า `AVAudioUnitEffect` เรียก AUAudioUnit ที่ลงทะเบียนไว้ได้ตามที่ออกแบบ และยังไม่ได้วัด CPU
- Smart EQ / Reference Match ปรับเฉพาะช่องซ้าย (หรือทั้งสองช่องเมื่อ LINK เปิด)
- ที่ HPF 20 Hz หรือ LPF 20 kHz ฟิลเตอร์ของด้านนั้นจะถูกข้าม
- ฟิลเตอร์ความถี่ต่ำมาก (ใกล้ 20 Hz) ใน Float32 อาจมี noise เพิ่ม ควรฟังและวัดก่อนใช้จริง


## เพิ่มเติมรอบนี้: คิวเพลงและการแชร์พรีเซ็ต (ยังไม่ได้คอมไพล์/ทดสอบ)

- **คิวเพลง:** เลือกหลายไฟล์พร้อมกัน, ＋โฟลเดอร์ (สแกนโฟลเดอร์ย่อย สูงสุด 300 ไฟล์), ก่อนหน้า/ถัดไป, สุ่ม, วนทั้งคิว, วนเพลงเดียว, ลบ/ล้างคิว และจำคิวไว้หลังปิดแอป ไฟล์ถูกคัดลอกเข้า sandbox ของแอป การลบจากคิวจะลบสำเนาด้วย (ไม่แตะไฟล์ต้นฉบับ)
- **เปลี่ยน sample rate ระหว่างเพลง:** เชื่อม player ใหม่ตามฟอร์แมตของไฟล์ก่อนเล่นทุกครั้งที่ต่างกัน
- **ล็อกสกรีน/Control Center:** Play/Pause/Next/Previous/เลื่อนตำแหน่ง และแสดงชื่อเพลง
- **SAFE AUTO TRIM:** ลด Trim อัตโนมัติเมื่อพีคเกิน −1 dBFS และค่อย ๆ คืนค่าเมื่อพีคต่ำกว่า −4 dBFS (ต่ำสุด −12 dB) อาจแกว่งเล็กน้อยกับเพลงที่ไดนามิกแรง
- **แชร์พรีเซ็ต:** รหัส `EQPRO1:` (บีบอัด zlib + base64), สร้าง QR, สแกน QR ด้วยกล้อง (ต้องอนุญาตกล้อง), วางรหัสในช่องนำเข้า
- **ความปลอดภัยข้อมูลนำเข้า:** พรีเซ็ตที่นำเข้า (JSON/รหัส/QR) ถูกตรวจขนาดอาร์เรย์และตัดค่าให้อยู่ในช่วง UI เพื่อกันแอปพังจากข้อมูลผิดรูป
- **สำรอง/คืนค่า:** ปุ่ม "สำรองตอนนี้ / คืนค่าล่าสุด" ในแท็บ SAVED

### ยังไม่มีในรุ่นนี้
Cloud preset (ต้องมีเซิร์ฟเวอร์), 6 OUT, EQ ครอบแอปอื่น/System EQ (iOS ไม่อนุญาต), รับเสียงจากแท็บเบราว์เซอร์, ไฟล์ OGG/OPUS


## เพิ่มจากการอ่านโค้ด APK (ยังไม่ได้คอมไพล์/ทดสอบ)

- **TDK • 100 พรีเซ็ต:** ดึงตารางเส้นโค้ง 100 ชุดจาก `index.html` ของ APK มาเป็น `FactoryPresets.swift` (11 จุดต่อชุด แล้วสอดแทรกเป็น 31 แบนด์ตามสูตรเดียวกับ APK) มีสวิตช์ "◆ แรง" สำหรับ 28 ชุดที่ APK ใช้เวอร์ชันแรงเป็นค่าเริ่มต้น เลือกได้จากเมนูในแท็บ MIX / EQ และ Undo ได้
- **LISTEN:** Stereo / Mono (L+R) / Side (L−R) / Left / Right ที่แท็บ STEREO ทำงานในโมดูล DSP (มิเตอร์และกราฟ L/R หลังมิกเซอร์จะแสดงตามโหมดที่ฟังอยู่)
- **XOVER:** ปุ่มคู่ความถี่แนะนำ 70/1800, 80/2000, 90/2200, 100/2400, 120/3200, 150/4000 และ FULL
- **จำโทนรายเพลง:** ★ จำโทน / เรียกโทน และสวิตช์เรียกอัตโนมัติเมื่อเปิดเพลงนั้น (ผูกกับชื่อไฟล์)
- **แตะตัวเลขของแบนด์เพื่อคืนค่า 0 dB**

### สิ่งที่ APK มีแต่ยังไม่ได้ทำ
- 6 OUT, Cloud, รับเสียงจากแท็บเบราว์เซอร์, EQ ครอบแอปอื่น


## รอบสุดท้ายก่อน build: Parametric แยก L/R และ Auto DJ (ยังไม่ได้คอมไพล์/ทดสอบ)

- **Parametric EQ แยก L/R:** LINK L/R + เลือกแก้ L หรือ R ที่หน้า PARAM (กราฟและสไลเดอร์แสดงช่องที่กำลังแก้) Scene/Preset/QR เก็บค่าช่องขวาและสถานะ LINK ด้วย; ปุ่ม FLAT/Reset ล้างทั้งสองช่องเมื่อปิด LINK
- **Auto DJ:** player สองตัว (deck A/B) เฟดข้ามเพลงแบบ Equal Power 1–12 วินาที เปิดสวิตช์ Auto DJ จะสุ่ม + วนทั้งคิว + ตั้งเฟด 6 วินาที (ปิดแล้วคืนค่าเดิม) ไม่เฟดเมื่อเปิด Loop เพลงเดียว; กด Stop/Pause/เลื่อนตำแหน่งระหว่างเฟดจะตัดจบทันที
- **ความเสี่ยงที่ต้องดูตอนทดสอบ:** ระหว่างเฟดต้องเปลี่ยนฟอร์แมตของ deck ที่สองถ้า sample rate ต่างกัน (ทำโดยไม่หยุด engine) ซึ่งอาจมีเสียงสะดุดเล็กน้อยบางเครื่อง

### สถานะรวม
ฟังก์ชันของ APK ที่ iOS ทำได้ถูกใส่ครบแล้ว ที่เหลือคือสิ่งที่ iOS ไม่อนุญาตหรือต้องมีเซิร์ฟเวอร์ (6 OUT, EQ ครอบแอปอื่น, รับเสียงแท็บเบราว์เซอร์, Cloud preset, OGG/OPUS)


## แก้จากผลทดสอบจริง (build.log + วิดีโอหน้าจอ)

- **build ผ่านแล้ว** (BUILD SUCCEEDED) จาก log ที่ส่งมา
- **หน้าจอเล็ก/มีแถบดำ:** log เตือนว่าไม่มี launch screen และ orientation ทำให้ iOS รันแอปแบบ compatibility; เพิ่มคีย์ใน `project.yml` (UILaunchScreen_Generation, UIApplicationSceneManifest_Generation, ทิศทางแนวตั้ง, UIRequiresFullScreen)
- **นำเพลงเข้าไม่ได้:** วิดีโอแสดงว่าเลือกไฟล์แล้วแต่ไม่มีอะไรเกิดขึ้น สาเหตุที่น่าจะเป็นคือมี `.fileImporter` สองตัวในหน้าเดียวกัน (ไฟล์ + โฟลเดอร์) ซึ่งทับกัน ตอนนี้เหลือตัวเดียวและสลับโหมดไฟล์/โฟลเดอร์ นอกจากนี้มีข้อความสถานะการนำเข้าใต้ปุ่ม และแถว "Stereo DSP node" ในแท็บ INFO เพื่อดูว่าโหนดเสียงสร้างสำเร็จหรือไม่
- ยังไม่ได้ยืนยันบนเครื่องจริงหลังแก้ ต้อง build ใหม่


## ทดสอบ 10 รอบ + กราฟิก/ไอคอน (รอบล่าสุด)

### ชุดทดสอบ `DSPTests/`
คอมไพล์โค้ดจริงของ DSP, ตัวประมวลผลเสียง (renderer) และฟังก์ชันตรวจพรีเซ็ต แล้วรัน 11 รอบ × 10 seed (598 เช็กต่อ seed ผ่านทั้งหมด ดู `RESULTS.txt`)
1. สัญญาณผ่านโดยไม่เปลี่ยน (44.1/48/96 kHz, mono/stereo, interleaved)
2. Graphic EQ วัดเกนจริง (+12 ที่ 1 kHz ฯลฯ) และช่องขวาไม่ขยับเมื่อแก้แต่ซ้าย
3. ตรรกะ LINK / COPY ของ Graphic และ Parametric
4. Parametric วัดจริงเทียบสูตร
5. Crossover LR4: −6 dB ที่ความถี่ตัด, ความชัน ~24 dB/oct, ผลรวม low+high คงที่, LPF 20 kHz ผ่าน 15 kHz
6. การต่อสายใน renderer: LISTEN, polarity, output gain, HPF/LPF, EQ แยกช่อง, bypass
7. ผลลัพธ์ไม่ขึ้นกับขนาด block (1 ถึง 4096)
8. 100 พรีเซ็ตเทียบกับผลที่รัน JavaScript จริงของ APK ด้วย node (ตรงทุกค่า ทั้งเวอร์ชันแรงและเวอร์ชันเดิม)
9. sample rate 8k–192k, เปลี่ยน rate กลางเพลง, ไฟล์มากกว่า 2 ช่อง
10. สุ่มเปลี่ยนพารามิเตอร์ 10,000 ครั้ง, ลาก slider ไม่เกิดเสียงคลิก, ส่งคำสั่งจากอีกเธรด
11. ตรวจพรีเซ็ตที่นำเข้า (ขนาดอาร์เรย์, NaN, การตัดค่า) และอ่าน scene รุ่นเก่าได้

ตรวจแล้วว่าเทสต์จับบั๊กได้จริง: ถ้าใช้ EQ ตัวเดิมที่ล้าง state ตอนขยับ slider จะเจอ "click" และถ้าใช้ crossover เดิมที่จำกัด 0.20×fs จะเจอ LPF 20 kHz ตัดเสียง 15 kHz

**ที่เทสต์นี้ไม่ครอบคลุม:** AVAudioEngine / AUAudioUnit บนเครื่องจริง, ตัวเลือกไฟล์, หน้าจอ SwiftUI, QR, กล้อง, Auto DJ, การเปลี่ยน sample rate ของ player ระหว่างเพลง (ต้องทดสอบบน iPhone) และ run บน Linux เท่านั้น (ดู `DSPTests/run_tests.sh`)

### กราฟิก/ไอคอน
- ไอคอนแอป 1024×1024 (แท่ง EQ + เส้นโค้ง) ใน `Assets.xcassets/AppIcon`, สี Accent
- โลโก้แท่ง EQ เคลื่อนไหวตามสถานะเล่น, แถบระดับเสียงใต้ส่วนหัว, ไอคอนบนทุกแท็บ, การ์ด Now Playing พร้อมสเปกตรัมจิ๋ว, พาเนลไล่เฉดสี


## ระบบ log / Diagnostics
แท็บ INFO ด้านล่างสุดมีหัวข้อ DIAGNOSTICS: แสดงสถานะ engine, sample rate/route เอาต์พุต, สถานะโหนด DSP, ไฟล์และคิว, ค่า EQ/Auto DJ และ log เหตุการณ์ 60 รายการล่าสุด (โหลดเพลง, นำเข้า, เฟด, ข้อผิดพลาดทุกข้อ) กดคัดลอกหรือแชร์แล้วส่งมาได้ ปุ่มล้าง log อยู่ข้างกัน
