# 9Router + OpenCode روی Railway

ریپوی آماده‌ی دیپلوی: 9Router را از همین ریپو روی Railway بالا می‌آورد، کلید و مدل‌های رایگان OpenCode را داخلش ثبت می‌کند و OpenCode را به آن وصل می‌کند. بعد از یک‌بار وصل کردن ریپو، هر push روی `main` خودکار بیلد و دیپلوی می‌شود.

همه‌ی دستورها و مسیرهای این راهنما روی نسخه‌ی واقعی 9router (0.5.128) اجرا و تست شده‌اند؛ `tests/smoke.sh` ۱۱ بررسی دارد.

## ۱. در این ریپو چه چیزی خودکار است

| کار | چه‌کسی انجام می‌دهد |
|---|---|
| بیلد ایمیج 9Router | `Dockerfile` (بر پایه‌ی `decolua/9router:latest`) |
| آدرس سلامت، سیاست ری‌استارت، بیلد با Dockerfile | `railway.json` |
| دیپلوی روی هر push | اتصال GitHub در Railway |
| بررسی سینتکس، shellcheck و اعتبار کانفیگ‌ها | `.github/workflows/ci.yml` |
| تست واقعی یک completion روی دیپلوی | همان workflow، دستی (`Run workflow`) |

دو کار یک‌باره دستی می‌ماند که Railway راه ندارد برایشان در کد: **متغیرهای محیطی** و **volume**. پایین توضیح داده شده.

## ۲. دیپلوی روی Railway

1. در Railway → **New Project → Deploy from GitHub repo** → همین ریپو را انتخاب کنید. اگر ریپو را نمی‌بینید، **Configure GitHub App** را بزنید و دسترسی‌اش را بدهید.
2. **Variables** این چهارتا را بسازید:
   ```
   INITIAL_PASSWORD   = یک رمز طولانی (حداقل ۱۲ کاراکتر)
   JWT_SECRET         = خروجی openssl rand -hex 32
   AUTH_COOKIE_SECURE = true
   DATA_DIR           = /app/data
   ```
   بدون `INITIAL_PASSWORD` ورود به داشبورد از اینترنت بسته می‌ماند.
3. سرویس → **Volumes** → یک volume با mount path `/app/data`. بدون آن، با هر دیپلوی کلیدها و مدل‌های ثبت‌شده پاک می‌شوند.
4. **Settings → Networking → Generate Domain** و پورت را `20128` بگذارید.
5. **Deploy**. آدرس سلامت و سیاست ری‌استارت از `railway.json` خوانده می‌شوند؛ قدم دیگری لازم نیست. دامنه را باز کنید و با `INITIAL_PASSWORD` وارد شوید.

از این به بعد هر push روی `main` → بیلد از `Dockerfile` → دیپلوی → گیت سلامت `/api/health`. اگر سلامت رد شود، دیپلوی قبلی سر جایش می‌ماند.

روش جایگزین اگر اتصال GitHub را نمی‌خواهید: Railway → **Deploy from a Docker Image** با `decolua/9router:latest` و همان متغیرها و volume.

برای تست محلی قبل از Railway:

```bash
cd deploy && cp .env.example .env   # مقدارها را پر کنید
docker compose up -d
```

## ۳. کلید و مدل‌ها با اسکریپت

```bash
chmod +x scripts/9router.sh
export NINE_ROUTER_URL="https://YOUR-9ROUTER.up.railway.app"
export NINE_ROUTER_PASSWORD="همان INITIAL_PASSWORD"

./scripts/9router.sh login            # کوکی ورود را ذخیره می‌کند
./scripts/9router.sh key railway      # کلید sk-... را می‌سازد و ذخیره می‌کند
./scripts/9router.sh add-free-models  # ۱۰ مدل رایگان + نام‌های کوتاه
./scripts/9router.sh models           # فهرست oc/*
./scripts/9router.sh test free-deepseek
./scripts/9router.sh doctor           # سلامت، ورود، کلید و یک درخواست واقعی
```

دستورهای دیگر:

```bash
./scripts/9router.sh alias my-model oc/big-pickle          # نام دلخواه
OPENCODE_API_KEY=sk-... ./scripts/9router.sh add-zen       # مسیر پولی glm-5.3-flash
./scripts/9router.sh models --all                          # همه‌ی مدل‌ها
```

`add-free-models` تکرارپذیر است و چیزی که از قبل هست را دست نمی‌زند. اسکریپت `curl` و `jq` می‌خواهد و کوکی و کلید را با دسترسی 600 در `~/.config/9router-cli` نگه می‌دارد.

برای تست کل مسیر روی هر دیپلوی (۱۱ بررسی، خروج غیرصفر در خطا):

```bash
NINE_ROUTER_URL="$NINE_ROUTER_URL" NINE_ROUTER_PASSWORD="$NINE_ROUTER_PASSWORD" ./tests/smoke.sh
```

## ۴. OpenCode روی Railway

قالب آماده: [railway.com/new/template/opencode-3](https://railway.com/new/template/opencode-3) — ایمیج `ghcr.io/anomalyco/opencode:2.3.2`، حجم `/data`، گارد رمز روی `/login`.

1. قالب را Deploy کنید و `OPENCODE_PASSWORD` را ست کنید (بدون آن رابط باز نمی‌شود).
2. دامنه را باز کنید → `/login` → با همان رمز وارد شوید.
3. مدل‌های رایگان داخل خود OpenCode بدون کلید کار می‌کنند.

**وصل کردن OpenCode به 9Router** (اختیاری، وقتی می‌خواهید OpenCode هم از کلید 9Router استفاده کند):

1. در سرویس OpenCode متغیر `NINE_ROUTER_API_KEY` را با کلید `sk-...` بسازید.
2. `scripts/opencode-provider.jsonc` را داخل کانتینر بگذارید در `/data/home/.config/opencode/opencode.json`, و `baseURL` را روی دامنه‌ی 9Router بگذارید.
3. در OpenCode مدل‌ها به شکل `9router/free-deepseek` صدا زده می‌شوند.

> این بخش برای OpenCode نسخه‌ی ۲ است. روی نسخه‌ی ۱ به‌جای `providers` از `provider` با پکیج `@ai-sdk/openai-compatible` استفاده می‌شود.

## ۵. CI و اسرار گیت‌هاب

`ci.yml` روی هر push و PR اجرا می‌شود: `bash -n`، `shellcheck -S warning` و پارس شدن `deploy/docker-compose.yml`، `railway.json` و `scripts/opencode-provider.jsonc`.

برای تست واقعی روی دیپلوی: **Settings → Secrets and variables → Actions** دو secret بسازید:

```
NINE_ROUTER_URL      = https://YOUR-9ROUTER.up.railway.app
NINE_ROUTER_PASSWORD = همان INITIAL_PASSWORD
```

بعد **Actions → ci → Run workflow**. اگر secretها نباشند، آن job سبز رد می‌شود (skip) و چیزی خراب نمی‌کند.

## ۶. استفاده از کلید در هر ابزار دیگر

```bash
curl https://YOUR-9ROUTER.up.railway.app/v1/chat/completions \
  -H "Authorization: Bearer $NINE_ROUTER_KEY" \
  -H "content-type: application/json" \
  -d '{"model":"free-deepseek","messages":[{"role":"user","content":"سلام"}]}'
```

Python (`openai`):

```python
client = OpenAI(base_url="https://YOUR-9ROUTER.up.railway.app/v1", api_key="sk-...")
client.chat.completions.create(model="oc/deepseek-v4.1-flash-free", messages=[...])
```

آدرس پایه همیشه `.../v1` است. `/v1/models` عمومی است ولی استنتاج بدون کلید 401 می‌دهد.

## ۷. رایگان و پولی

**glm-5.3-flash روی OpenCode رایگان نیست.** تست واقعی:

```
model: glm-5.3-flash        → 401 {"type":"AuthError","message":"Missing API key."}
price در فهرست OpenCode:    → input $0.15 / output $0.50 per 1M
```

مدل‌های رایگان واقعی، که همه با کلید 9Router جواب دادند:

| مدل | شناسه در 9Router |
|---|---|
| DeepSeek V4.1 Flash Free | `oc/deepseek-v4.1-flash-free` |
| MiMo V2.6 Flash Free | `oc/mimo-v2.6-flash-free` |
| Big Pickle | `oc/big-pickle` |
| Iceman Free | `oc/iceman-free` |
| Flint 40B Free | `oc/flint-40b-free` |
| HY4 Flash Free | `oc/hy4-flash-free` |
| Nemotron 3.5 Lightning Free | `oc/nemotron-3.5-lightning-free` |
| Nemotron 3.5 Super VL Free | `oc/nemotron-3.5-super-vl-free` |
| Seaglass Alpha Free | `oc/seaglass-alpha-free` |
| SubQ Savant 1.4 Free | `oc/subq-savant-1.4-free` |

این‌ها بدون حساب و بدون کلید OpenCode کار می‌کنند، ولی سقف مصرفشان بر اساس IP است و `FreeUsageLimitError` می‌دهند. برای glm-5.3-flash کلید پولی OpenCode (Zen) لازم است؛ مسیرش `add-zen` است.

## ۸. خطاهای رایج

| پیام | معنا | کار |
|---|---|---|
| `FreeUsageLimitError` / 429 | سقف IP برای مسیر رایگان | صبر، IP دیگر، یا کلید پولی (`add-zen`) |
| `AuthError: Missing API key` / 401 | مدل رایگان نیست (مثل glm-5.3-flash) | `add-zen` |
| `RegionError` / 403 | مدل در منطقه‌ی IP سرور نیست | مدل دیگر |
| `502 ... resolve is undefined` | ایمیج قدیمی 9Router | `decolua/9router:latest` را دوباره pull کنید |
| ورود داشبورد از راه دور بسته است | `INITIAL_PASSWORD` ست نشده | متغیر را ست و redeploy کنید |
| `Invalid credential` / 503 | کلید بالادست (Zen) غلط است | کلید را در `add-zen` تازه کنید |
| دیپلوی روی healthcheck گیر می‌کند | پورت دومنه با 20128 یکی نیست | پورت دامنه را `20128` بگذارید |

## ۹. محدودیت‌ها

- مسیر `oc/*` همان مسیر رایگان خود OpenCode است؛ 9Router خودش را به‌جای کلاینت OpenCode معرفی می‌کند. سهمیه‌اش بر اساس IP است و ممکن است بدون اطلاع تغییر کند — برای سرویس جدی روی کلید پولی حساب کنید.
- کلید 9Router روی همان سرور معتبر است؛ اگر volume را پاک کنید، کلیدها هم می‌روند.
- glm-5.3-flash و بقیه‌ی مدل‌های پولی فقط با کلید Zen کار می‌کنند و هزینه‌شان به حساب OpenCode شما می‌رود، نه 9Router.
- متغیرها و volume در Railway قابل تعریف در `railway.json` نیستند؛ همان دو کار یک‌باره‌ی دستی می‌مانند.

## ۱۰. ساختار ریپو

```
Dockerfile                       ایمیج 9Router برای بیلد روی Railway
railway.json                     بیلدر، گارد سلامت، سیاست ری‌استارت
.github/workflows/ci.yml         سینتکس + shellcheck + پارس کانفیگ‌ها + تست اختیاری دیپلوی
scripts/9router.sh               login، ساخت کلید، افزودن مدل‌ها، test، doctor
scripts/opencode-provider.jsonc  کانفیگ provider برای OpenCode 2
tests/smoke.sh                   ۱۱ بررسی روی یک نمونه‌ی زنده
deploy/docker-compose.yml        اجرای محلی 9Router
```
