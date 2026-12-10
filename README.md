# opentt — открытый TikTok (HushFeed) со сборкой в GitHub Actions

Приватный проект: собирает официальный TikTok + открытые патчи HushFeed, подписывает своим ключом,
публикует APK в приватный релиз и уведомляет в Telegram. Никаких чужих мод-APK и никаких подписок.

---

## Как это работает

```
GitHub Actions (cron каждые 3 часа)
  │
  ├─ 1. resolve.sh   — берёт последний стабильный релиз патчей SysAdminDoc/hushfeed,
  │                    проверяет sha256 по SHA256SUMS.txt,
  │                    спрашивает у Morphe `list-versions`, какую версию TikTok бандл поддерживает
  │                    (источник истины — сам .mpp, а не README)
  ├─ 2. fetch-apk.sh — APKPure API → подписанный URL нужного versionCode → скачивание бандла
  ├─ 3. verify.sh    — package, versionCode, versionName, сертификат TikTok (SHA-256)
  ├─ 4. build.sh     — APKEditor merge сплитов → morphe-desktop patch → подпись нашим keystore
  ├─ 5. verify.sh    — подпись валидна, сертификат = наш, применено ≥ min_applied_patches патчей
  └─ 6. release + Telegram
```

Если релиз `tiktok-<версия>-hf<версия патчей>` уже существует — сборка пропускается (кроме `workflow_dispatch` с `force`).

### Почему так

- **APKMirror не годится**: `download.php` закрыт Cloudflare managed challenge, автоматизация невозможна.
  APKPure отдаёт тот же официальный билд по API и работает с датацентр-IP.
- **Версию берём из бандла**, а не из README: README в теге часто отстаёт от содержимого `.mpp`.
- **Подпись только своей ключом**: сборки обновляются поверх друг друга, данные и логин сохраняются.
- **Проверка сертификата TikTok** до патчинга: защита от подмены исходника на «оптимизированный».

---

## Репозиторий

```
.github/workflows/build.yml   workflow сборки
scripts/resolve.sh            поиск релиза патчей + целевой версии
scripts/fetch-apk.sh          загрузка официального бандла
scripts/verify.sh             проверки stock/patched
scripts/build.sh              merge + patch + sign + build-info
scripts/notify.sh             Telegram
config.json                   пины версий инструментов и хеши
```

### Секреты репозитория

| Secret | Обязателен | Что это |
|---|---|---|
| `KEYSTORE_B64` | да | keystore в base64 (PKCS12) |
| `KEYSTORE_PASSWORD` | да | пароль keystore и ключа |
| `TELEGRAM_BOT_TOKEN` | нет | токен бота |
| `TELEGRAM_CHAT_ID` | нет | куда слать |
| `vars.KEYSTORE_ALIAS` | нет | alias, по умолчанию `opentt` |

Keystore лежит в `~/CascadeProjects/keystores/opentt/` (папка immutable).
**Потеря ключа = невозможность обновить приложение без удаления данных.**

---

## Установка на телефон

Сборка приватная, поэтому:

1. Скачать APK из приватного релиза (нужен доступ к репозиторию).
2. Поставить: `adb install -r TikTok-<версия>-HushFeed.apk` или открыть файл на телефоне.
3. Первый переход со сторонней сборки — только через `adb uninstall` (подпись другая).

Автообновления на телефоне: **Obtainium** → Add App → GitHub → URL приватного репозитория +
fine-grained PAT (`Contents: read`). Тогда новые релизы ставятся поверх сами.

---

## Факты по текущей сборке

| Что | Значение |
|---|---|
| package | `com.zhiliaoapp.musically` |
| версия | 48.1.3 / versionCode 2024801030 |
| патчи | HushFeed v0.87.0, 144 применённых |
| сертификат TikTok | `9041803e91bcb814b4b4399fb5c85a91640b755e5e8ba76813814bf4cf2ab5ba` |
| наш ключ | `65395862f6d97cde66fbb580a1e9bf49f11659978e5a89fd9dff1d4cda598c71` |
| morphe-desktop | 2.6.3 (`21f8c7a3…`) |
| APKEditor | 1.4.9 (`a9cd40df…`) |
| устройство | HONOR NTH-NX9, Android 13, arm64-v8a |

Что умеет сборка (главное): скачивание без вотермарки (в т.ч. когда автор запретил), фото/звук/SRT,
фильтр рекламы и Shop, скорость, фон, приватность, русский экран настроек
`Профиль → ☰ → Настройки и конфиденциальность → Условия и политики → HushFeed`.

---

## Известные ограничения

- Модифицированный клиент нарушает ToS TikTok: возможны капча, непроходящие лайки/подписки.
- В РФ CDN TikTok может резаться — скачивание даёт пустые файлы; лечится VPN/DPI-bypass, не патчем.
- Play Store не обновит приложение (подпись другая) — обновления только из наших релизов.
- Google-логин требует ReVanced GmsCore; проще по номеру.
- Регион по умолчанию у патчей — США. Беларуси в пресетах нет (73 страны), меняется вручную
  (MCC/MNC: МТС `25701`, A1 `25702`, life:) `25704`). Значение хранится в данных приложения
  и переживает обновления.

---

## Статус

- Репозиторий: `quonaro/opentt` (private), ветка `master`.
- CI проверен 2026-12-10: сборка 1m46s, релиз `tiktok-48.1.3-hf0.87.0` с тремя ассетами.
- Повторный запуск без изменений корректно уходит в ветку «nothing new» (~15s).
- Cron: `17 */3 * * *` (каждые 3 часа).

## Roadmap

1. **Форк HushFeed с пресетом BY по умолчанию** — `SimPresets.java` + дефолты в `Settings.java`
   (`simspoof_iso=by`, `mccmnc=25701`, `op_name=MTS`, `time_zone=Europe/Minsk`, `SIM_SPOOF=true`).
   Требует токен со scope `read:packages` (Gradle тянет Morphe-зависимости из GitHub Packages).
2. Автоматическая установка на телефон (отказались: CI только в облаке).
3. Проверка `apksigner` для minSdk 23 — Morphe подписывает только v2, поэтому verify идёт с `--min-sdk-version 24`.
