# Google Play / Apple App Store 인앱 상품(IAP) 등록 가이드

앱 코드(`lib/platform/purchases.dart`, `assets/my/catalog.json`)는 **Google Play Billing**과 **Apple StoreKit**을 모두 연동한 상태입니다.
코인은 전철 탑승(무료 플레이)으로만 모으고, **비소모성 역 배경 20종 + 특별 열차 5종(총 25종)** 만 스토어 직구로 판매합니다.

> **설계 장점**
> - 유료 코인 슬롯(도박성)·확률형 아이템·일본 자금결제법(선불식 지급수단) 심사 리스크 없음
> - 비소모성(영구 소장) 상품만 판매하므로 별도 백엔드 서버 없이도 Apple / Google **구매 복원** 완벽 지원
> - 콘솔에 활성화된 상품만 스토어 현지화 가격(`₩3,300` / `¥320` / `$1.99`)으로 자동 노출됨

---

## 1. 등록할 상품 ID 전체 표 (총 25종 · 모두 비소모성 Non-Consumable)

- **Android 패키지명**: `jp.tsugiwa.tsugiwa_metro`
- **iOS 번들 ID**: `jp.tsugiwa.tsugiwaMetro`

| 상품 ID (복붙용) | 등급 | 권장 일본가 | 권장 한국가 | 권장 미국가 | 상품명 (한국어 / 일본어 / 영어) |
|---|---|---:|---:|---:|---|
| `scene.tokyo` | 베이직 | ¥320 | ₩3,300 | $1.99 | 도쿄역 배경 / 東京駅ホーム / Tokyo Station Scene |
| `scene.shinjuku` | 베이직 | ¥320 | ₩3,300 | $1.99 | 신주쿠역 배경 / 新宿駅ホーム / Shinjuku Station Scene |
| `scene.asakusa` | 베이직 | ¥320 | ₩3,300 | $1.99 | 아사쿠사역 배경 / 浅草駅ホーム / Asakusa Station Scene |
| `scene.ginza` | 베이직 | ¥320 | ₩3,300 | $1.99 | 긴자역 배경 / 銀座駅ホーム / Ginza Station Scene |
| `scene.tottori_tottori` | 베이직 | ¥320 | ₩3,300 | $1.99 | 돗토리역 배경 / 鳥取駅ホーム / Tottori Station Scene |
| `scene.tottori_yonago` | 베이직 | ¥320 | ₩3,300 | $1.99 | 요나고역 배경 / 米子駅ホーム / Yonago Station Scene |
| `scene.tottori_sakaiminato` | 베이직 | ¥320 | ₩3,300 | $1.99 | 사카이미나토역 배경 / 境港駅ホーム / Sakaiminato Station Scene |
| `scene.tottori_koiyamagata` | 베이직 | ¥320 | ₩3,300 | $1.99 | 고이야마가타역 배경 / 恋山形駅ホーム / Koi-Yamagata Station Scene |
| `scene.osaka_umeda` | 베이직 | ¥320 | ₩3,300 | $1.99 | 오사카 우메다역 배경 / 大阪・梅田ホーム / Osaka Umeda Scene |
| `scene.osaka_castle` | 베이직 | ¥320 | ₩3,300 | $1.99 | 오사카성역 배경 / 大阪城ホーム / Osaka Castle Scene |
| `scene.osaka_shinsekai` | 베이직 | ¥320 | ₩3,300 | $1.99 | 신세카이역 배경 / 新世界ホーム / Shinsekai Scene |
| `scene.fukuoka_nakasu` | 베이직 | ¥320 | ₩3,300 | $1.99 | 나카스역 배경 / 中洲ホーム / Nakasu Scene |
| `scene.fukuoka_momochi` | 베이직 | ¥320 | ₩3,300 | $1.99 | 모모치 해변역 배경 / 百道浜ホーム / Momochi Beach Scene |
| `scene.sendai_aoba` | 베이직 | ¥320 | ₩3,300 | $1.99 | 센다이역 배경 / 仙台ホーム / Sendai Scene |
| `scene.sendai_matsushima` | 베이직 | ¥320 | ₩3,300 | $1.99 | 마쓰시마역 배경 / 松島ホーム / Matsushima Scene |
| `scene.sapporo_odori` | 베이직 | ¥320 | ₩3,300 | $1.99 | 오도리 공원역 배경 / 大通公園ホーム / Odori Park Scene |
| `scene.sapporo_otaru` | 베이직 | ¥320 | ₩3,300 | $1.99 | 오타루 운하역 배경 / 小樽運河ホーム / Otaru Canal Scene |
| `train.kidosha` | 베이직 | ¥320 | ₩3,300 | $1.99 | 느긋한 기동차 / のんびり気動車 / Local Diesel Train |
| `scene.sakura` | 노말 | ¥530 | ₩5,500 | $3.99 | 벚꽃 역 배경 / 桜の駅ホーム / Sakura Station Scene |
| `scene.hanabi` | 노말 | ¥530 | ₩5,500 | $3.99 | 불꽃놀이의 밤 배경 / 花火の夜ホーム / Fireworks Night Scene |
| `scene.xmas` | 노말 | ¥530 | ₩5,500 | $3.99 | 크리스마스 역 배경 / クリスマス駅ホーム / Christmas Station Scene |
| `train.yako` | 노말 | ¥530 | ₩5,500 | $3.99 | 야행호 열차 / 夜行号 / Night Express Train |
| `train.tenbo` | 노말 | ¥530 | ₩5,500 | $3.99 | 전망호 열차 / 展望号 / Panorama Train |
| `train.oni` | 프리미어 | ¥750 | ₩7,700 | $4.99 | 도깨비호 열차 / 鬼列車 / Oni Express Train |
| `train.ryusei` | 레어 | ¥1,100 | ₩11,000 | $7.99 | 류세이호 열차 / 流星号 / Ryusei Express Train |

---

## 2. Google Play Console 등록 및 테스트 순서

1. **결제 프로필 연결**: Google Play Console → 설정 → 결제 프로필(판매자 계정) 등록
2. **릴리즈 AAB 빌드** (절대 `TSUGIWA_UNLIMITED_COINS` 플래그를 넣지 마세요):
   ```powershell
   C:/dev/flutter/bin/flutter.bat build appbundle --release --obfuscate --split-debug-info=build/symbols --dart-define-from-file=secrets.json
   ```
   생성 파일: `build/app/outputs/bundle/release/app-release.aab`
3. **내부 테스트 트랙에 AAB 먼저 업로드**:
   - Play Console은 `BILLING` 권한이 포함된 AAB가 한 번 이상 업로드되어야 인앱 상품 메뉴가 열립니다.
4. **인앱 상품 25개 등록**:
   - 수익 창출 → 제품 → **인앱 상품**에서 위 표의 ID 25개를 일회성 상품(비소모성)으로 생성 후 **활성화(Activate)**
5. **라이선스 테스터 0원 결제 테스트**:
   - Play Console → 설정 → 라이선스 테스트에 본인 Gmail 추가
   - 내부 테스트 링크로 앱 설치 후 「테스트 카드, 항상 승인됨」으로 역 배경 구매 및 「설정 → 구매 복원」 확인

---

## 3. Apple App Store Connect 등록 및 테스트 순서

1. **Apple Developer Program(유료) 가입 및 유료 앱 계약 체결**:
   - App Store Connect → 비즈니스(계약, 세금 및 금융 거래)에서 **유료 앱 계약**·은행 계좌·세금 양식(W-8BEN) 완료
2. **앱 생성 & 번들 ID 확인**:
   - Bundle ID: `jp.tsugiwa.tsugiwaMetro` (In-App Purchase 기능 활성화 확인)
3. **앱 내 구입(In-App Purchases) 25개 등록**:
   - 25종 모두 **비소모품(Non-Consumable)** 으로 등록
   - 각 상품에 스크린샷(상점 구매 시트 캡처 1장)과 심사 메모를 채워 상태를 **제출 준비 완료(Ready to Submit)** 로 설정
4. **정식 서명 IPA 빌드 및 TestFlight 테스트**:
   - `codemagic.yaml`의 `ios-unsigned`는 무료 사이드로드 테스트용(`TSUGIWA_UNLIMITED_COINS=true`)입니다.
   - App Store 배포 시에는 `TSUGIWA_UNLIMITED_COINS` 없이 서명된 Release IPA를 TestFlight에 올려 샌드박스 계정으로 결제 및 **구매 복원**을 검증하세요.
5. **첫 버전 심사 제출**:
   - 앱 버전 심사 페이지의 **「앱 내 구입 및 구독」 섹션에 25개 상품을 함께 연결**해 제출하면 됩니다.

---

## 보안 설정 (출시 전 한 번)

### Google Play 라이선스 키 넣기 (가짜 결제 차단)

1. Play Console → 수익 창출 설정 → **라이선스** 에서 Base64 공개 키(긴 한 줄)를 복사
2. `secrets.json` 에 추가 (이 파일은 git에 올라가지 않습니다):
   ```json
   {
     "ODPT_KEY": "...",
     "PLAY_LICENSE_KEY": "MIIBIjANBgkq..."
   }
   ```
3. 위 빌드 명령 그대로 다시 빌드

키가 들어가면 앱이 Google Play의 서명을 확인하고, 서명이 맞지 않는 결제(결제 위조 도구)는 아이템을 주지 않습니다.
키가 비어 있거나 잘못 붙여 넣어 키로 읽히지 않으면 확인 없이 기존처럼 동작합니다(정상 구매자가 막히지 않도록).
iPhone은 StoreKit이 Apple 서명을 직접 확인하므로 따로 넣을 것이 없습니다.

### 환불된 상품 회수 (Android)

돈으로 산 상품이 Google Play의 보유 목록에서 **이틀 이상** 빠져 있으면 앱에서 회수합니다(장착 중이면 기본값으로 돌아감).
슬롯이나 코인으로 얻은 상품은 대상이 아닙니다. Play 로그인이 잠깐 풀린 경우처럼 잘못 회수되더라도, 목록에 다시 나타나면 다음 실행 때 자동으로 돌아옵니다.

### 난독화

빌드 명령의 `--obfuscate --split-debug-info=build/symbols` 는 앱 안의 클래스·함수 이름을 알아볼 수 없게 바꿉니다.
`build/symbols` 폴더는 오류 로그를 해석할 때 필요하니 출시한 버전 것은 따로 보관하세요.
