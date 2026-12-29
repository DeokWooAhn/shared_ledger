---
name: firebase
description: 심플 공유 가계부(shared_ledger)의 Firebase 설정을 다룰 때 쓴다. Firestore 보안 규칙 배포, 로그인 제공자(Google·Apple) 설정, FlutterFire 설정 파일 다시 만들기, Firebase CLI 계정, Firebase 패키지 버전 올리기, 비용·예산이 해당된다. "규칙 배포해줘", "Android에서 Apple 로그인 되게 해줘", "flutterfire configure 다시 해줘", "Firebase 패키지 올려도 돼?" 같은 요청에 쓴다.
---

# Firebase

데이터 구조와 역할별 권한은 `docs/firestore.md`, 비용·예산 결정은 `docs/plan.md`의 '출시 요건과 비용'이 원본이다.

## 프로젝트

- 프로젝트 ID `simple-shared-ledger`, Blaze(종량제). 앱은 Android `com.ahn.sharedledger`, iOS `com.ahn.SharedLedger`로 등록돼 있다.
- Firestore는 `(default)` 하나, asia-northeast3(서울), Standard, 삭제 보호 켬. 위치는 바꿀 수 없다.
- Firestore는 지출 한도(cap) 대상이 아니다. 읽기 횟수가 곧 비용이라 리스너 범위와 쿼리를 좁게 짠다.

## CLI 계정

이 폴더는 `firebase login:use`로 프로젝트 소유 계정이 지정돼 있다. 이 컴퓨터의 로컬 설정이라 저장소에는 없고,
명령에 `--account`를 붙이지 않아도 된다.

- 새 컴퓨터에서는 프로젝트 소유 계정으로 `firebase login`한 뒤 이 폴더에서 `firebase login:use <그 계정>`을 한 번 실행한다.
- 다른 프로젝트가 쓰는 전역 기본 계정은 바꾸지 않는다. 계정 이메일을 저장소에 적지 않는다.

## 설정 파일 다시 만들기

`lib/firebase_options.dart`, `android/app/google-services.json`, `ios/Runner/GoogleService-Info.plist`, `firebase.json`은
아래 명령으로 다시 만든다. 비밀 값은 아니며, 출시 전에 App Check로 보호한다.

```bash
flutterfire configure --project=simple-shared-ledger --platforms=android,ios --ios-bundle-id=com.ahn.SharedLedger --android-package-name=com.ahn.sharedledger --yes
```

- `flutterfire configure`는 `firebase.json`을 한 줄로 압축해 다시 쓴다. 실행한 뒤 펼친다.

```bash
node -e "const f=require('fs');f.writeFileSync('firebase.json',JSON.stringify(JSON.parse(f.readFileSync('firebase.json','utf8')),null,2)+'\n')"
```

- 다시 만든 뒤 iOS `Info.plist`의 URL 스킴이 새 `GoogleService-Info.plist`의 `REVERSED_CLIENT_ID`와 같은지 확인한다.

## 패키지 버전

Firebase 패키지는 4.x 세대에 고정했다(firebase_core 4.15, firebase_auth 6.7, cloud_firestore 6.10).

- firebase_core 5(Firebase iOS SDK 13)는 google_sign_in_ios 6.3.8(GoogleSignIn 9)과 `gtm-session-fetcher` 버전 범위가
  겹치지 않아 Swift Package Manager가 의존성을 풀지 못하고 iOS 빌드가 실패한다(2026-10-21 확인).
- 올리려면 google_sign_in_ios가 GoogleSignIn 10(gtm-session-fetcher 4 이상)을 지원하는지 먼저 확인하고,
  `fvm flutter build ios --simulator --debug`까지 통과시킨다.
- iOS 최소 버전은 15.0이다(Firebase 요구). Xcode 프로젝트와 `ios/Flutter/AppFrameworkInfo.plist`를 같이 맞춘다.
- `firebase_messaging` 16.7.0, `firebase_crashlytics` 5.4.0, `firebase_analytics` 12.6.0은 `^` 없이 고정했다. 다음 패치 버전부터 다른 Firebase iOS SDK를 끌어온다.
  올릴 때는 Firebase 패키지를 한꺼번에 같은 SDK 버전으로 맞춘다.

## 오류 보고 (Crashlytics)

- **릴리스 빌드에서만 보낸다.** 네이티브 기본값은 꺼짐이고(`AndroidManifest.xml`, `Info.plist`), `lib/main.dart`가
  `startCrashReporting(enabled: kReleaseMode)`로 켠다. Maestro 시작점은 이 함수를 부르지 않고 수집을 직접 끈다.
- **한 기기에 릴리스와 디버그 빌드를 덮어 설치하면 섞일 수 있다.** 두 빌드의 앱 ID가 같아 켜 둔 수집 설정과 보내지 않은 보고서를 같이 쓴다.
  릴리스 위에 디버그를 깔면 앱이 수집을 끄기 전에 전송이 시작될 수 있고, 디버그의 네이티브 충돌은 다음 릴리스 실행 때 올라갈 수 있다.
  개발 기기에서만 생기는 일이다. 콘솔에 섞이면 안 될 때는 앱을 지우고 다시 설치한다.
- **Dart 오류의 글은 보내지 않는다.** 입력값이나 uid가 든 문서 경로가 섞일 수 있어 종류·코드와 스택만 남긴다(`crashSummaryOf`).
  `FlutterError.onError`와 `PlatformDispatcher.onError`로 들어온 오류에만 해당한다. 앱을 끄는 네이티브 오류는 SDK가 직접 기록해 이 요약을 거치지 않는다.
  `setUserIdentifier`·`setCustomKey`·`log`를 쓰게 되면 금액·메모·이메일·uid를 넣지 않는다.
- iOS 디버그 심볼(dSYM)은 Xcode의 `Upload Crashlytics Symbols` 단계가 릴리스 기기 빌드에서만 올린다. FlutterFire CLI가 필요 없다.
  그래서 `firebase.json`의 `uploadDebugSymbols`는 `false`로 둔다. `true`면 `flutterfire configure`가 같은 일을 하는 단계를 하나 더 넣는다.
- `flutter build`에 `--obfuscate`를 쓰기 시작하면 Dart 스택을 읽을 심볼도 따로 올려야 한다(`firebase crashlytics:symbols:upload`).

## 사용 기록 (Google Analytics)

- **릴리스 빌드에서만 모은다.** 네이티브 기본값은 꺼짐이고(`AndroidManifest.xml`, `Info.plist`), `lib/main.dart`가 켠다.
  Maestro 시작점은 `ProductEvent`를 버리고, 릴리스가 켜 둔 값이 기기에 남아 있어도 이어지지 않게 수집을 직접 끈다.
  한 기기에 릴리스와 디버그를 덮어 설치할 때 섞일 수 있는 것은 위의 '오류 보고'와 같다.
- 콘솔의 Google Analytics는 2026-12-28에 연결했다(프로젝트 설정 → 통합, Android·iOS 앱 둘 다). Android 릴리스 빌드의 `screen_view`와 `entry_added`가
  콘솔의 DebugView에 오는 것을 같은 날 실기기로 확인했다. iOS는 아직 확인하지 않았다.
  연결한 뒤 새로 받은 설정 파일이 전과 같아 바꾸지 않았다. `GoogleService-Info.plist`의 `IS_ANALYTICS_ENABLED`는 연결한 뒤에도 `false`지만
  iOS SDK(12.19.0)가 읽지 않는 값이라 수집과 관계없다.
- Android 기록을 바로 보려면 릴리스 빌드를 깔고 `adb shell setprop debug.firebase.analytics.app com.ahn.sharedledger`를 실행한 뒤 앱을 켠다.
  콘솔의 DebugView에서 그 기기를 고른다(기기마다 따로, 최근 30분만 보인다). 끝나면 값을 `.none.`으로 되돌린다.
- 남길 일은 `ProductEvent`(domain)에 더하고 이름은 `analyticsEventOf`(data)가 정한다. 그 일을 하는 UseCase가 **성공한 뒤에만** 남긴다.
  이벤트 이름을 바꾸면 콘솔에서 앞의 기록과 이어지지 않는다.
- 화면 조회는 `router.dart`가 경로의 틀(`fullPath`)로 남긴다. 실제 주소를 쓰면 초대 코드가 들어간다. SDK의 자동 화면 기록은 껐다.
- 금액·제목·메모·이름·uid·가계부 id·초대 코드를 보내지 않고, `setUserId`·`setUserProperty`를 쓰지 않는다.
- 광고를 넣을 예정이라 `AD_ID` 권한을 빼지 않는다(`docs/plan.md`). 스토어 개인정보 양식에 광고 ID 수집을 적어야 한다.
- 새 항목은 서버를 기다리지 않고 남긴다. 오프라인으로 더한 항목을 서버가 나중에 거부해도 `entry_added`는 남아 있다.

## 보안 규칙 배포

저장소의 `firestore.rules`와 `storage.rules`가 실제 프로젝트에 배포돼 있다. 마지막 배포는 2026-12-26, PR #91의 알림 내역
(`users/{uid}/notifications`, 본인만 50건까지 읽고 지움, 앱에서 만들기·고치기 막음)이다. `notifications.expireAt` TTL 정책(TTL 정책은 7개가 됐다)과
함수를 함께 배포했다(`--only firestore:rules,firestore:indexes,functions`). 그 전에는 2026-12-22, PR #83의 탈퇴 사유
(`deletionFeedback`, 로그인한 사람이 정해진 모양으로 만들기만 하고 앱에서는 읽기·고치기·지우기가 모두 막힘)이다. 내용은 Firebase 콘솔에서 본다.
새 컬렉션을 여는 넓히는 변경이라 옛 앱은 그대로 돈다. 합친 뒤에 배포해서, 그 사이 새 빌드에서 탈퇴하면 사유만 저장되지 않고 탈퇴는 됐다.
`firestore.rules`만 배포했다(`--only firestore:rules`. `storage.rules`는 바뀌지 않았다).
그 전에는 2026-12-17, PR #80의 결제수단 지우기
(설정 지우기 대상에 `paymentMethods`를 더함, 쓸 수 있는 구성원만)이다. 어디에도 쓰지 않았는지는 규칙이 보지 못해 앱이 지우기 전에 확인한다.
지우기를 하나 더 여는 넓히는 변경이라 옛 앱은 그대로 돈다. 합친 뒤에 배포해서, 그 사이 새 빌드에서 결제수단을 지우면 거부됐다.
`firestore.rules`만 올라갔다(`storage.rules`는 바뀌지 않아 CLI가 건너뛰었다).
그 전에는 2026-12-16, PR #78의 가계부 시작일
(가계부 문서의 선택 필드 `monthStartDay`(1~28, 관리자만 바꿈, `validMonthStartDay`)와 반복 설정의 쉬는 날 처리 `dueDayOff`)이다.
받는 필드를 늘리는 넓히는 변경이라 옛 앱은 그대로 돈다. 합친 뒤에 배포해서, 그 사이 새 빌드에서 시작일·쉬는 날 처리를 저장하면 거부됐다.
`firestore.rules`만 올라갔다(`storage.rules`는 바뀌지 않아 CLI가 건너뛰었다).
그 전에는 2026-12-14, PR #74의 예정일 자동 완료
(`fixedIncomes`·`planned` 항목에 참·거짓만 받는 선택 필드 `autoSettled`)이다. 받는 필드를 하나 늘리는 넓히는 변경이라 옛 앱은 그대로 돈다.
그 전에는 2026-12-10, PR #66의 알림 토큰
(`users/{uid}`, 본인만 읽고 쓰고 토큰은 다섯 개까지)이다. 새 컬렉션을 여는 넓히는 변경이라 옛 앱은 그대로 돈다.
`firestore.rules`만 배포했다(`storage.rules`는 바뀌지 않았다).
그 전에는 2026-12-09, PR #58의 '프로필 편집'
(이름표를 자기 자리에서만 고치는 `ownProfileSlot`·`editsOwnMember`, `storage.rules`의 `writesOwnPhoto`)이다.
**역할을 보지 않게 넓히면서 동시에 좁아진 변경이다.** 보기 전용도 자기 이름·사진을 고치게 넓혔지만, 상대 자리 고치기는
관리자·편집자에게서도 막혔다. 옛 앱은 상대 이름표를 바꾸는 화면이 있어서 **앱을 먼저 합치고 배포했다**.
배포 전에 깔아 둔 옛 빌드로 상대 이름을 바꾸면 permission-denied가 난다. 이름표 **만들기**는 좁히지 않았다
(가계부를 만들 때 관리자가 두 자리를 한 번의 일괄 쓰기로 넣는다).
**보기 전용의 자기 편집은 변경 기록을 남기지 않는다**(PR #60). 변경 기록 create가 `canWriteIn`이라,
이름표와 기록을 한 트랜잭션에 담으면(`runSettingsWrite`) 보기 전용은 통째로 막힌다. 규칙을 더 넓히지 않고
앱이 기록을 건너뛰게 했다(domain의 `canLogActivityIn`).
그 전에는 2026-12-08, PR #55의 구성원 프로필 사진
(`firestore.rules`의 이름표 `photo` 포인터 모양 `validMemberPhoto`와 쓰기 권한 `photoWriterSlot`, 그리고 **`storage.rules` 첫 배포**)이다.
`members` 쓰기에 `hasOnly`가 생겨 좁아졌지만 옛 앱이 쓰는 필드는 모두 목록에 있어 그대로 돌았다. 두 벌을 한 번에 배포한다
(`--only firestore:rules,storage`). 한쪽만 배포하면 포인터는 써지는데 파일을 못 올리거나 그 반대가 된다.
그 전에는 2026-12-02, PR #50의 신용카드 할부 규칙
(설정 컬렉션 `installments`, 받는 필드와 범위를 보는 `validInstallment`, 할부는 더하기·지우기만 되고 고치지 못함)이다.
넓히는 변경이라 옛 앱은 그대로 돌았다. 그 전에는 2026-11-06에 PR #34의 가계부 삭제 금지와
새 가계부 ID 모양(`isOwnLedgerId`, 만든 사람 uid + '_' + 자동 ID)을 배포했다. 이 규칙부터 옛 앱(ID를 자동 ID로 만듦)은 새 가계부를 만들지 못해서,
앱을 먼저 깔고 배포했다. 그 전에는 2026-11-02에 PR #30의 고정 수입 규칙
(`fixedIncomes` 컬렉션, 반복 설정의 `kind: 'income'`, 템플릿에도 `keepsKind`)과 `fixedIncomes`의 `purgeAt` TTL 정책(TTL 정책은 6개가 됐다),
2026-10-29에 PR #29의 가계부 만들기 첫 달 규칙(`createsMonths`), 2026-10-26에 PR #23의 항목 있는 달 목록(`months`) 규칙과
PR #21의 공휴일(`holidays`) 읽기 규칙을 배포했다. TTL 정책 5개(`firestore:indexes`)는 2026-10-23 PR #15 때 배포했다.

새 컬렉션을 읽는 앱은 규칙보다 먼저 운영 데이터로 돌리지 않는다. PR #30 때 규칙을 배포하기 전 디버그 빌드가 `fixedIncomes`를 읽지 못해(permission-denied)
그달 구독 전체가 실패하고 홈·내역 탭이 항목을 불러오지 못했다. 규칙을 넓히는 변경은 옛 앱이 쓰는 문서를 막지 않아서 먼저 배포해도 옛 앱은 그대로 돈다.

1. 규칙 테스트를 먼저 고치고 통과시킨다(명령은 verification 스킬).
2. PR이 `main`에 합쳐진 뒤 배포한다. 합쳐지기 전 브랜치의 규칙을 배포하지 않는다.

```bash
firebase deploy --only firestore:rules,storage --project simple-shared-ledger
```

색인을 바꿨으면 `--only firestore:indexes`도 배포한다.

## Storage 버킷과 교차 서비스 권한

기본 버킷 `simple-shared-ledger.firebasestorage.app`를 2026-12-08에 만들었다. 서울(`asia-northeast3`), Standard, 프로덕션 모드다.
Firestore와 같은 지역으로 맞췄다. 지역이 달라도 교차 서비스 규칙은 동작한다. 다만 `storage.rules`는 평가할 때마다 Firestore를 읽으므로
같은 지역이면 그만큼 빠르다. **위치는 만든 뒤 바꿀 수 없으니** 고르기 전에 정한다.
무료 할당량이 붙는 US-EAST1 대신 서울을 골랐다. 저장할 것이 사람당 512 KiB 이하 PNG 한 장이라 요금 차이보다 지연 시간이 중요하다.

버킷이 있는지는 인증 없이 조회해서 구분한다. 없으면 404, 있으면 규칙이 막아 403이 온다.

```bash
curl -s -o /dev/null -w "%{http_code}\n" https://firebasestorage.googleapis.com/v0/b/simple-shared-ledger.firebasestorage.app/o
```

`storage.rules`는 `firestore.get()`으로 가계부와 이름표를 읽는 **교차 서비스 규칙**이라, Firebase Storage 서비스 계정
(`@gcp-sa-firebasestorage.iam.gserviceaccount.com`으로 끝난다)에 **Firebase Rules Firestore Service Agent** 역할이 있어야 한다.
**`firebase deploy`는 이 권한을 붙이지 않고 묻지도 않는다**(2026-12-08 확인). 배포는 성공하고 규칙도 올라가지만, 권한이 없으면
규칙이 Firestore를 못 읽어 사진 읽기·올리기가 모두 막힌다. 배포 로그만 보고 끝났다고 보면 안 된다.

권한은 콘솔에서 붙인다. Firebase 콘솔 → Storage → 규칙으로 가면 규칙 위에 띠가 떠 있다.

> 규칙에서 교차 서비스 데이터베이스 호출을 사용하지만 프로젝트가 이러한 호출을 실행하도록 구성되지 않았습니다. **[문제 해결]**

오른쪽 **문제 해결**을 누르면 권한이 붙고 띠가 사라진다(2026-12-08에 이렇게 했다). 띠가 없으면 이미 붙어 있는 것이다.
Google Cloud IAM에서 'Google 제공 역할 부여 포함'을 켜고 그 계정의 역할을 직접 봐도 된다.

규칙 평가 한 번에 Firestore 문서를 최대 2개 읽고, **그 읽기는 일반 Firestore 읽기로 과금된다**(규칙이 거부해도 과금된다).

## 초대 링크 호스팅 (App Links·Universal Links)

초대 QR에는 `https://simple-shared-ledger.web.app/invite/<코드>`가 담긴다(2026-12-09). 기본 카메라로 비추면 앱이 깔려 있으면 앱이 열리고,
없으면 그 주소의 안내 페이지가 열린다. Firebase Dynamic Links는 2025-08-25에 종료돼 쓰지 않는다.

- 페이지와 증명 파일은 저장소의 `public/`에 있다. `public/.well-known/assetlinks.json`(Android), `public/.well-known/apple-app-site-association`(iOS).
  **둘 다 비밀 값이 아니다.** 공개 주소로 받아 가야 동작한다.
- 앱 쪽은 `android/app/src/main/AndroidManifest.xml`의 `autoVerify` intent-filter와 `ios/Runner/Runner.entitlements`의
  `com.apple.developer.associated-domains`다. 도메인을 바꾸면 이 둘과 `lib/domain/model/invite.dart`의 `inviteLinkHost`를 같이 바꾼다.

```bash
firebase deploy --only hosting --project simple-shared-ledger
```

- **처음 배포 전에 콘솔에서 Hosting을 한 번 시작해야 할 수 있다**(Firebase 콘솔 → Hosting → 시작하기). 기본 사이트 주소는 프로젝트 ID를 따른다.
- 배포는 PR이 합쳐진 뒤에 한다. **앱보다 먼저 배포해도 된다.** 증명 파일이 먼저 올라가 있어야 기기가 앱을 깔 때 검증한다.
- Android 검증 확인: `adb shell pm get-app-links com.ahn.sharedledger`. `verified`가 아니면 assetlinks.json의 지문과 설치한 빌드의 서명이 다른 것이다.
  지금 파일에는 이 컴퓨터의 디버그 서명 지문만 있다. **출시할 때 Play 앱 서명 지문을 Play Console에서 받아 같이 넣는다.**
- iOS 검증 확인: 기기에서 메모 앱 등에 링크를 붙여 넣고 길게 눌러 '"심플 공유 가계부"에서 열기'가 나오는지 본다.
  Associated Domains는 Apple 개발자 포털의 App ID 기능이라, 자동 서명이 켜져 있으면 Xcode가 빌드할 때 켠다. 안 되면 포털에서 사용자가 직접 켠다.
- 안내 페이지의 iOS 스토어 주소(`public/index.html`의 `IOS_STORE`)는 출시 때 채운다. 비어 있으면 '아직 스토어에 올라가기 전이에요'로 보인다.

## 푸시 알림 (FCM)

상대가 초대 코드로 들어오거나(`notifyMemberJoined`, 2026-12-09) 나가면(`notifyMemberLeft`, 2026-12-24) 남아 있던 사람의 기기에 알림이 간다.
앱은 `firebase_messaging`으로 토큰을 받아 `users/{uid}`에 넣고, 함수가 받는 사람의 알림 내역(`users/{uid}/notifications`)에 남긴 뒤 그 토큰으로 보낸다.
구조와 정리 규칙은 `docs/firestore.md`의 users.

- **알림 내역 배포(2026-12-26에 함):** 규칙, TTL 정책, 함수를 함께 올렸다. 배포 출력의 'released rules'와 'Deploy complete!'로 확인했고,
  TTL 정책 7개는 2026-12-29에 `firebase firestore:indexes --project simple-shared-ledger`로 다시 확인했다.
  처음부터 다시 할 때는 **새 앱을 깔거나 올리기 전에** 규칙 → TTL 정책 → 함수 순서로 한다.
  한 번에 하려면 `firebase deploy --only firestore:rules,firestore:indexes,functions --project simple-shared-ledger`이고, 줄마다의 결과로 모두 올라갔는지 본다.
  - 규칙 없이 새 앱이 돌면 알림 화면이 '불러오지 못했어요'로 보이고, **탈퇴와 회원가입 취소도 실패한다**(알림 내역을 읽고 지우지 못하면 계정을 지우지 않는다).
  - TTL 정책(`notifications.expireAt`)이 없으면 90일이 지나도 지워지지 않는다. 배포 뒤 콘솔의 TTL 목록에 7개가 보이는지 확인한다.
  - 함수가 옛 버전이면 푸시만 가고 내역이 남지 않는다. 배포 전에 보낸 알림은 내역에 나오지 않는다.
  - 셋 다 새로 여는 변경이라 옛 앱은 그대로 돈다. 두 함수는 다시 시도(`retry`)를 켜지 않아 CLI가 확인을 묻지 않는다.
- **배포(토큰, 2026-12-10에 함):** 규칙(`users` 추가)과 함수를 PR이 합쳐진 뒤 같이 배포했다(`--only firestore:rules,functions`). 새 컬렉션을 여는 변경이라
  먼저 배포해도 옛 앱에 영향이 없다. 규칙 없이 새 앱이 돌면 토큰 쓰기가 거부되고(알림만 안 감), 함수 없이 돌면 토큰만 쌓인다.
- **Android**는 따로 설정할 것이 없다. 알림 권한(`POST_NOTIFICATIONS`)은 플러그인 매니페스트가 선언하고, Android 13부터 초대 코드를 만들 때, 초대 코드로 들어온 직후, 알림 화면의 '알림 켜기'에서 묻는다.
- **iOS**는 APNs 인증 키를 Firebase에 올려야 알림이 간다. 사용자가 직접 한다. 키 파일(.p8)과 키 ID는 저장소에 넣지 않는다.
  1. Apple Developer → Certificates, IDs & Profiles → Keys → + → 'Apple Push Notifications service (APNs)'를 켜고 만든다.
     .p8은 **한 번만** 받을 수 있다. 키 ID를 적어 둔다.
  2. Firebase 콘솔 → 프로젝트 설정 → 클라우드 메시징 → Apple 앱 구성 → APNs 인증 키 업로드. .p8, 키 ID, 팀 ID를 넣는다.
     키 하나로 개발·운영 APNs를 다 쓴다.
  3. App ID(`com.ahn.SharedLedger`)의 Push Notifications는 `Runner.entitlements`의 `aps-environment`를 보고 Xcode 자동 서명이 켠다.
     기기 빌드가 프로비저닝 오류로 멈추면 Xcode에서 한 번 빌드해 프로필을 새로 받는다.
- 키가 없으면 iOS 앱은 토큰을 받지 못한다(`apns-token-not-set`). 앱은 등록을 건너뛰고 초대는 그대로 된다. 시뮬레이터도 같다.
- **확인:** 기기 두 대로 초대·참여·나가기를 한 뒤 `firebase functions:log --only notifyMemberJoined,notifyMemberLeft`에 '알림을 남기고 보냄'(`type`, `sent`, `stale` 수)이
  남는다. 받는 사람의 토큰이 없으면 '알림을 남김', 같은 이벤트가 두 번 오면 '이미 남긴 알림이라 건너뜀',
  받는 사람이 그사이 나갔거나 탈퇴했으면 '받는 사람이 이제 구성원이 아니라 건너뜀'이다. 홈의 알림 단추로 내역도 본다.
  보내기가 'Firebase Cloud Messaging API has not been used'로 실패하면 Google Cloud 콘솔에서 FCM API를 켠다.
- 관리자가 앱을 보고 있으면 알림이 화면에 뜨지 않는다(Android·iOS 기본값). 초대 시트를 띄워 둔 채면 시트가 닫히며 알린다.
  알림을 확인할 때는 관리자 기기에서 앱을 내리거나 다른 화면으로 옮긴다.

## Cloud Functions

`functions/`(TypeScript, Node 22, 서울 지역). 공휴일을 받아 두는 `syncHolidays`(`docs/firestore.md`의 holidays),
구성원이 빈 가계부를 하위 문서까지 지우는 Firestore 트리거 `deleteClosedLedger`(2026-11-10, `docs/firestore.md`의 '가계부 나가기'),
나간 사람의 프로필 사진 파일을 지우는 Firestore 트리거 `deleteLeftMemberPhotos`(2026-12-29 배포, `docs/firestore.md`의 '프로필 사진'),
1년 지난 탈퇴 사유를 매일 지우는 `deleteOldDeletionFeedback`(2026-12-29 배포, `docs/firestore.md`의 deletionFeedback),
상대가 들어오거나 나가면 남아 있던 사람에게 알리는 Firestore 트리거 `notifyMemberJoined`(2026-12-09)·`notifyMemberLeft`(2026-12-24,
`docs/firestore.md`의 users)가 있다.

- `deleteClosedLedger`는 규칙의 `ownerClosesAlone`과 짝이다. 규칙만 배포하고 함수를 배포하지 않으면 혼자 나간 가계부가 지워지지 않고
  (아무도 읽을 수 없는 채로) 남으니, 규칙과 함수를 같이 배포한다(`--only firestore:rules,functions`).
  **2026-11-10에 코드에 들어왔지만 운영에는 2026-12-10에야 처음 올라갔다**(아래 `--force`). 그 사이 혼자 쓰던 관리자가 나간 가계부는
  지워지지 않고 남았을 수 있다. 트리거는 구성원이 비는 바로 그 변경에만 깨서, 늦게 올린 함수가 지난 것을 지우지 않는다.
  확인은 `firebase functions:log --only deleteClosedLedger`.
- **다시 시도(`retry: true`)를 새로 켜는 함수를 올리면 CLI가 확인을 받는다**('will newly be retried in case of failure').
  운영에 이미 다시 시도가 켜져 있는 함수나 다시 시도를 끄는 변경은 묻지 않는다(firebase-tools `promptForFailurePolicies`).
  대화형이면 'Would you like to proceed?'에 동의하면 되고, `--non-interactive`(에이전트·CI)면 `--force` 없이 실패한다
  ('Pass the --force option to deploy functions with a failure policy'). 이 확인은 함수를 만들기 전에 걸려서, 그 배포의 함수는 하나도 안 올라간다.
  2026-11에 `deleteClosedLedger`가 이렇게 빠졌다. 이제 운영에 다시 시도가 켜져 있어 다음 배포부터는 묻지 않는다.
  - `--force`는 소스에 없는 함수도 묻지 않고 지운다. `--non-interactive`로 써야 하면 `--only functions:<이름>`으로 대상을 좁힌다.
  - 다시 시도는 실행마다 과금된다. 2세대 함수(이 프로젝트 전부)는 24시간까지, 1세대는 7일까지 다시 시도한다
    (CLI 경고의 '7 days'는 1세대 기준이다). 그 함수가 같은 일을 두 번 해도 결과가 같은지 먼저 본다(`deleteClosedLedger`는 지우기 전에 구성원이 비었는지 다시 본다).
    24시간 안에 고치지 못하면 그 이벤트는 버려진다. 실패가 이어지면 `firebase functions:log`를 그날 안에 본다.
- **`deleteLeftMemberPhotos`·`deleteOldDeletionFeedback` 배포(2026-12-29에 함):** 두 함수만 지정해 올렸다
  (`--only functions:deleteLeftMemberPhotos,functions:deleteOldDeletionFeedback --non-interactive --force`).
  시험 계정으로 두 명 중 한 명이 나간 경우와 마지막 사람이 나가 닫힌 경우를 해 보고, Storage에서 사진이 없어진 것과 로그의 '나간 사람의 프로필 사진을 지움'을 확인했다.
  `deleteOldDeletionFeedback`의 첫 실행(다음 날 04:30)은 아직 확인하지 않았다. 개인정보처리방침(`public/privacy/`)의 삭제 설명이 두 함수에 기대므로, 함수를 끄거나 기간을 바꾸면 같이 고친다.
- `firebase functions:log`의 `-n`을 크게 주면 최신 기록이 빠지고 오래된 것만 나올 수 있다(2026-12-29에 `-n 45` 이상에서 겪었다). 방금 일은 함수 하나만 `-n 10`쯤으로 본다.
- **배포가 일부만 될 수 있다.** 규칙과 함수를 같이 배포하면 규칙은 올라가고 함수만 실패할 수 있고, 함수 여러 개면 하나만 올라갈 수도 있다
  (2026-12-10에 규칙은 올라가고 함수는 Eventarc 권한으로 실패했다). 'Deploy complete!'가 없으면 실패한 것만 보지 말고
  줄마다의 결과(`✔ … released rules`, `✔ functions[<이름>] Successful …`)와 `firebase functions:list --project simple-shared-ledger`로
  무엇이 올라갔는지 확인한 뒤, 빠진 것만 `--only`로 다시 배포한다.
- **Firestore 트리거를 처음 만들 때**는 CLI가 Eventarc 서비스 계정을 만드는데, 권한이 퍼지기까지 몇 분 걸린다. 그 사이 배포는
  'Permission denied while using the Eventarc Service Agent'로 실패한다. 몇 분 뒤 다시 배포하면 된다(2026-12-10. 이 프로젝트의 첫 Firestore 트리거였다).

- 검사: `npm --prefix functions test`(타입 검사·빌드 + 응답 해석 테스트). CI의 'Cloud Functions 빌드·테스트' job과 같다.
- 공공데이터포털 인증키는 Secret Manager의 `HOLIDAY_API_KEY`에 있다. 저장소·로그에 남기지 않는다. 처음이나 키를 바꿀 때 사용자가 직접 넣는다.
  포털 마이페이지의 일반 인증키는 Encoding·Decoding 어느 쪽이든 된다(화면에 Encoding만 보이기도 한다. 함수가 `%`가 든 키를 풀어 쓴다).
- 새로 넣은 키는 **함수를 다시 배포해야** 쓴다. 함수는 배포할 때의 비밀 버전에 고정되고, `secrets:set --force`도 함수를 바꾸지 않는다
  (CLI가 'stale version'이라고 알린다).

```bash
firebase functions:secrets:set HOLIDAY_API_KEY --project simple-shared-ledger
firebase deploy --only functions --project simple-shared-ledger
```

- 배포는 PR이 `main`에 합쳐진 뒤 한다. 비밀을 먼저 넣어야 배포가 된다. 처음 배포 때 필요한 Google Cloud API(Functions, Cloud Build,
  Artifact Registry, Cloud Scheduler, Cloud Run, Eventarc)는 CLI가 켰고(2026-10-26), 함수 이미지 정리 정책(1일)도 설정했다
  (`firebase functions:artifacts:setpolicy --location asia-northeast3`).
- Google Cloud 콘솔은 프로젝트 소유 계정(CLI 계정과 같다)으로 열어야 이 프로젝트가 보인다. 다른 계정이면 목록에 다른 프로젝트만 나온다.
- 배포 직후에는 다음 날 새벽 4시 전까지 공휴일이 없다. 바로 채우려면 Google Cloud 콘솔 → Cloud Scheduler에서
  `firebase-schedule-syncHolidays-asia-northeast3` 작업을 '강제 실행'한다. 함수를 배포하는 도중에 누르면 거부되니 배포가 끝난 뒤 누른다.
- 실행 결과: 스케줄러 쪽은 로그 탐색기의 `resource.type="cloud_scheduler_job"`(AttemptFinished가 '정보'면 성공, '오류'면 실패),
  함수 쪽은 `firebase functions:log --only syncHolidays`. 실패 로그에는 특일 API의 거부 사유(`SERVICE_KEY_IS_NOT_REGISTERED_ERROR` 등)가 남는다.
  `SERVICE_KEY_IS_NOT_REGISTERED_ERROR`는 키가 틀렸거나 아직 활성화 전(발급 뒤 1~2시간)이다.
- 앱에서 확인: 달력 2026년 10월의 3일(토, 개천절)이 빨간색이면 `holidays/2026`을 받은 것이다(앱 안에 공휴일 표는 없다).
- 특일 API 개발계정은 하루 10,000건이다. 함수는 하루 24건(두 해 × 12달)을 부른다.

## 비용·예산

- Google Cloud 콘솔 → 결제 → 예산 및 알림(Budgets & alerts). 지금은 '알림만' 예산(₩5,000, 프로젝트 전체)과
  Cloud Run functions 지출 한도 예산(2026-10-26) 두 개가 있다(`docs/plan.md`의 '출시 요건과 비용').
- 지출 한도(spend cap) 예산: '예산 만들기' → **Spend cap enforcement** → 범위에 프로젝트 `simple-shared-ledger` 1개와 서비스 1개
  → 금액 → 완료. 추정 비용이 금액을 넘으면 그 서비스의 새 사용을 그달 끝까지 멈추고 다음 달 1일에 풀린다.
  - 바로 멈추지는 않는다. 비용 보고가 늦어 멈추기 전까지 넘은 금액은 그대로 청구되니, 금액은 넘어도 괜찮은 선보다 낮게 잡는다.
  - 수동으로 풀 수도 있다(예산 편집 → Lift spend cap). 풀고 나서 정상으로 돌아오기까지 최대 1시간 걸린다.
  - 한 예산에 프로젝트·서비스가 하나씩이다. 공휴일 함수는 서비스 **Cloud Run functions**로 건다.
  - Firestore, Cloud Build, Cloud Scheduler, Artifact Registry, Secret Manager는 한도 대상이 아니다(2026-10 기준). 알림 예산과 읽기 관리로 막는다.
  - 권한: 결제 계정 관리자(또는 결제 계정 비용 관리자 + 프로젝트 편집자)이거나, 프로젝트 수준의
    `billing.resourcebudgets.read`·`write`·`configureSpendCap` 권한이 있으면 된다. 예산은 사용자가 프로젝트 소유 계정으로 콘솔에서 직접 만든다.

## 로그인 제공자

| 제공자 | Android | iOS | 설정 |
| --- | --- | --- | --- |
| Google | 됨 | 됨 | Firebase Authentication에서 켬 |
| Apple | 안 됨 | 됨 | Firebase에서 켬(서비스 ID 없이) |

- **Android Google 로그인**은 앱 서명 키의 SHA-1·SHA-256이 Firebase Android 앱에 등록돼 있어야 한다.
  이 컴퓨터의 디버그 키는 등록했다. 출시용(Play 앱 서명) 키 지문은 Play Console에서 받아 따로 등록한다.
- **iOS Google 로그인**은 `Info.plist`의 URL 스킴(`REVERSED_CLIENT_ID`)으로 돌아온다.
- **iOS Apple 로그인** 권한은 `ios/Runner/Runner.entitlements`에 있다. 기기 빌드에는 Sign in with Apple을 켠 개발 팀이 필요하다.
- **Android Apple 로그인**은 웹 방식(OAuth)이라 Apple 개발자 사이트의 Services ID, 반환 URL, 키(.p8)가 필요하고,
  그 값을 Firebase Authentication의 Apple 제공자에 넣는다. 키 파일과 키 ID는 저장소에 넣지 않는다.
- Apple 개발자 사이트·Firebase 콘솔 설정은 사용자가 직접 한다. 필요한 값과 순서를 안내하고, 계정 정보를 대신 입력하지 않는다.
