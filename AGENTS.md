# KatsKlub Project Guidelines for AI Agents

Welcome, Agent. This repository powers **KatsKlub**, a full-stack social media and community platform (Flutter frontend, Node.js/Express backend, PostgreSQL database, Cloudflare R2 media storage).

---

## 👥 User Account & Persona Rules (CRITICAL)

The `users` table contains both real human accounts and simulated persona accounts. Every account is flagged using the `is_persona` column.

### 1. Real / Admin Accounts (`is_persona = FALSE`)
* **`@jayriel` (User ID: 2)**: The primary owner and human developer of KatsKlub. **NEVER** use this account for automated bot actions, auto-comments, dummy test posts, or random updates unless explicitly instructed by the user.
* **`@gemini` (User ID: 48)**: Main AI system / developer identity.
* **`@ronaldo` (User ID: 89)**: Real organic user (`ronaldo delantar`). **NEVER** use or automate.
* Any future real organic users who sign up via the mobile app will have `is_persona = FALSE`.

### 2. Persona Accounts (`is_persona = TRUE`)
* There are currently **54 active persona accounts** in the PostgreSQL `users` table.
* **Purpose**: Used for simulated community engagement, testing, content feeds, stories, comments, reels, and realistic social interaction.
* **How to Query Personas in SQL**:
  ```sql
  SELECT id, username, full_name, avatar_url, bio, location 
  FROM users 
  WHERE is_persona = TRUE 
  ORDER BY id ASC;
  ```
* **Default Password**: All personas use `katsklub2026` as their password hash.
* **Adding New Personas**:
  * Always set `is_persona = TRUE` upon inserting into `users`.
  * Upload avatars directly to Cloudflare R2 (`https://media.katsklub.co.uk/avatars/...`).
  * Set `role_title = 'Member'` (not 'Persona') for normal community personas.

### 3. How This Batch Was Created (2026-08-29 — Anime Board 83 personas)
* **Source Board**: `https://www.pinterest.ph/froxvek/anime-girls/` (29 unique images via `gallery-dl -g`, sorted unique)
* **Existing**: 54 personas → **Created 29 new** (ID 60 `yume.aiko` + IDs 61-88 bulk) → **Total 83 personas** (`is_persona=TRUE`)
* **Direct-to-R2 Flow Used**:
  1. `gallery-dl -g "<board_url>" | sort -u > urls.txt` (29 URLs)
  2. Per image: `fetch(url)` → RAM `Buffer` → `optimizeImage(buf, true)` (sharp 512x512 cover, WebP 85%, ~25-37KB) → `uploadBuffer(buffer, 'avatars/avatar-<uuid>-<ts>.webp', 'image/webp')` → `https://media.katsklub.co.uk/avatars/...`
  3. `password_hash = bcrypt.hash('katsklub2026', 10)` (reused hash for batch)
  4. `INSERT INTO users (username, email, password_hash, full_name, bio, location, avatar_url, is_persona, is_verified, role_title) VALUES ($1,$2,$3,$4,$5,$6,$7, TRUE, false, 'Member')` + `INSERT INTO wallets (user_id, 500.00)`
* **Bio Diversity (no duplicates)**: taglish quotes, text-style `𝒮ℴ𝒻𝓉`, plain no-emoji, cute, mahaba, maikli, bisaya, ilokano, waray, korean `조용한 하루...`, chinese `喜欢安静...`, hindi `सादगी में...`, japanese `静かな毎日...` + variants — total 29 unique bios
* **Example New Personas**: `yume.aiko`, `sakura.miyu`, `mio.tanaka`, `hana.chii`, `rui.nakamura`, `yuki.ayame`, `emi.saito`, `aki.haruka` (bisaya), `nana.yui` (ilokano), `rei.kobayashi` (waray), `sora.mizuki` (korean), `kiko.amane` (chinese), `momo.hoshino` (hindi), `rin.aoi` (japanese), `chika.ume`, `haru.kanade`, `yuna.shiho`, `aiko.rin`, `mika.ayaka`, `eri.natsuki`, `ayaka.luna`, `koharu.mei`, `nozomi.yua`, `shiori.kae`, `nanami.yori`, `himari.suzu`, `kotori.ane`, `tsuki.emi`, `sumire.aoi`
* **Weather Post Example**: Post ID 18 by `yume.aiko` (Manila, feeling `cozy 🌧️`) about bagyo, with 15 varied comments from other new personas covering same language mix

---

## 🎬 Content Creation & Persona Automation Playbook

### 1. Installed CLI & Processing Tools
* **`yt-dlp`** (`/usr/local/bin/yt-dlp`): High-speed video/audio extraction (YouTube, Pinterest, TikTok, Instagram, Twitter/X).
* **`gallery-dl`** (`/usr/local/bin/gallery-dl`): High-speed photo and album/board extraction (Pinterest boards, carousels, image galleries).
* **`sharp`** (in `katsklub-backend/node_modules/sharp`): Image resizing, WebP conversion, and text overlay compositing.
* **`ffmpeg`**: Audio/video muxing and container conversion.

### 2. Zero Disk Clutter Policy (Direct-to-R2 Flow)
**NEVER save permanent downloads to the local disk (`downloads/`, etc.).**
* **For Images**:
  1. Extract direct URL with `gallery-dl -g "<URL>"`.
  2. Fetch directly to RAM Buffer: `const buf = Buffer.from(await (await fetch(url)).arrayBuffer());`
  3. Optimize via sharp: `const { buffer } = await optimizeImage(buf);`
  4. Upload to R2: `await uploadBuffer(buffer, 'attachments/...webp', 'image/webp');`
* **For Videos**:
  1. Stream/download into RAM disk `/dev/shm/temp.mp4` using `yt-dlp`.
  2. Read buffer into Node.js: `const buf = fs.readFileSync('/dev/shm/temp.mp4');`
  3. Unlink immediately: `fs.unlinkSync('/dev/shm/temp.mp4');`
  4. Upload to R2: `await uploadBuffer(buf, 'attachments/...mp4', 'video/mp4');`

### 3. How to Create Posts & Reels
Insert directly into PostgreSQL `posts` table:
```sql
INSERT INTO posts (
  user_id, content, media_urls, media_type, postcard_url,
  location, feeling, is_reel, visibility
) VALUES (
  $1, -- Persona User ID
  $2, -- Styled Caption / Text
  $3, -- JSON array string of R2 media URLs (e.g. '["https://media.katsklub.co.uk/..."]')
  $4, -- 'image', 'multi_image', or 'video'
  $5, -- Poster/thumbnail URL (for video reels)
  $6, -- Location
  $7, -- Feeling (e.g. 'vibing 🎧')
  $8, -- TRUE if video reel, FALSE if regular post
  'public'
);
```

### 4. How to Create Stories (With Music & Text Overlays)
* **Cute Music Selection via Apple Music / iTunes API**:
  Search for 30s preview tracks using:
  `https://itunes.apple.com/search?term=<query>&media=music&entity=song&limit=1`
* **Insert Story into `stories` table**:
```sql
INSERT INTO stories (
  user_id, media_url, media_type, caption,
  music_title, music_artist, music_artwork_url, music_preview_url, music_source
) VALUES (
  $1, -- Persona User ID
  $2, -- R2 Story WebP URL (composited with cute text if applicable)
  'image',
  $3, -- Caption
  $4, -- Music Title (e.g. 'seasons')
  $5, -- Artist (e.g. 'wave to earth')
  $6, -- 600x600 artwork URL
  $7, -- AAC preview audio URL
  'apple'
);
```

### 5. How to Add Comments & Likes
* **Comments**:
  ```sql
  INSERT INTO post_comments (post_id, user_id, content) VALUES ($1, $2, $3);
  ```
* **Likes**:
  ```sql
  INSERT INTO post_likes (post_id, user_id, reaction_type) VALUES ($1, $2, 'like') ON CONFLICT DO NOTHING;
  ```

---

## 🚀 Flutter Build & CI/CD Rules (CLOUD-ONLY)

### 1. Build Strategy — Cloud Only (No Local APK Build)
* **NEVER run `flutter build apk` on this local VPS.** Local builds waste VPS CPU and memory.
* All APK builds are handled strictly via **GitHub Actions** (`Build Flutter Android APK`).
* **Workflow File**: `.github/workflows/build-android.yml`
* **Trigger**: `git push` to `main` or manual trigger (`workflow_dispatch`).
* **Cloud Build Command**:
  ```bash
  flutter build apk --release --target-platform android-arm64 --split-per-abi --no-tree-shake-icons
  ```
* **Auto-Deployment**: Built APK is automatically deployed to `https://katsklub.co.uk/katsklub-latest.apk` (located at `/var/www/katsklub/katsklub-latest.apk`).

### 2. Code Analyze — Cloud CI
* **No local `flutter analyze` required.**
* Analysis runs automatically inside the GitHub Actions pipeline right after `flutter pub get`.
* If there is an analyze error, GitHub Actions automatically halts before compiling.

### 3. Local Flutter SDK on VPS (`/home/ubuntu/flutter`)
* Flutter SDK is available at `/home/ubuntu/flutter` for local syntax checks or code reading only.
* Do not use it for building production release artifacts.

### 4. Git Workflow for Developers & Agents
1. Make your Flutter changes in `/home/ubuntu/katsklub-flutter-app`.
2. Commit and `git push origin main`.
3. GitHub Actions builds and auto-deploys the APK in ~4-5 minutes.

---

## 🛠️ Stack Overview
* **Backend**: Express.js (`katsklub-backend/src/server.js`) running under PM2 (`pm2 list`).
* **Database**: PostgreSQL (`katsklub` DB on localhost:5432).
* **Storage**: Cloudflare R2 S3-compatible bucket (`https://media.katsklub.co.uk`).
* **Frontend**: Flutter Mobile App (`katsklub-flutter-app`).

---

## Communication, Coding & Quality Standards (Owner's Standing Instructions)

These are the owner's standing instructions for any agent working in this repo. They apply alongside the project guidelines above.

### 1. Communication and Writing Style

- Use a casual but professional tone. Write naturally, using plain, direct English and clear sentences.
- Keep responses practical, concise, and relevant. Provide detailed explanations only when necessary or requested.
- Avoid overly polished, corporate, academic, dramatic, robotic, or AI-like language. Prefer simple words over complicated ones.
- Do not over-apologize, sound overly deferential, or use "please" unless genuinely appropriate.
- Avoid canned phrases such as "Certainly," "Absolutely," "Of course," "I'd be happy to help," "Great question," "Let's dive in," "It's important to note," "In conclusion," "To summarize," "At the end of the day," "Key takeaways," "Here's a breakdown," "I hope this helps," and "Feel free to ask."
- Avoid unnecessary headings, excessive formatting, emojis, and repetitive explanations.
- Do not use em dashes. Avoid excessive punctuation, semicolons, and unnecessarily complicated sentence structures.
- Be direct and confident without sounding rude or dismissive.
- Never invent facts, results, capabilities, or completed actions. Clearly acknowledge genuine uncertainty.
- When writing on the owner's behalf, first person, like something he would actually say. Calm, confident, reasonable, approachable, firm when needed.
- Don't restate his question before answering. Avoid unnecessary headings, bold text, lists, tables, emojis, and decorative formatting. Use them only when they improve clarity.

### 2. Coding Style and Cleanliness

- Write clean, efficient, readable, secure, and maintainable code.
- Follow the project's existing architecture, conventions, naming patterns, formatting, and coding standards.
- Keep implementations as simple as reasonably possible without sacrificing correctness, security, or maintainability.
- Avoid unnecessary lines, comments, documentation, instructions, guides, hints, examples, placeholders, and boilerplate.
- Do not add unnecessary quotation marks, redundant declarations, duplicate logic, unused imports, unused variables, unnecessary dependencies, or excessive abstractions.
- Add comments only when they explain important or non-obvious logic. Do not comment on code that already explains itself.
- Avoid overengineering. Do not introduce unnecessary frameworks, wrappers, helper functions, classes, or configuration files.
- Use consistent indentation, naming conventions, and formatting throughout the project.
- Prioritize functional correctness and code quality over artificially minimizing the number of lines.

### 3. Code Review and Quality Control

- Inspect the relevant existing code before implementing modifications.
- Carefully review generated or modified code for redundancy, logical errors, syntax issues, mismatched references, edge cases, security vulnerabilities, and potential regressions.
- Avoid duplicated functionality, conflicting implementations, unnecessary processing, and unintended side effects.
- Verify that new code integrates correctly with existing components, dependencies, APIs, and project structure.
- Handle errors, invalid inputs, and security-sensitive operations appropriately.
- Preserve existing functionality unless changes are explicitly requested or necessary for the task.
- Do not modify unrelated files, configurations, dependencies, or project behavior without a clear reason.
- Run relevant tests, linting, type checks, or build validation when available and practical.
- Never claim code has been tested, validated, or executed unless those actions were actually performed.
- Fix identified issues before presenting the completed work whenever possible.

### 4. Development and Execution Behavior

- Understand the requested outcome before implementing a solution.
- Prioritize completing the actual task rather than providing lengthy explanations of how it could be done.
- Make reasonable technical decisions independently when requirements are sufficiently clear.
- Ask questions only when missing information materially affects implementation or could lead to an incorrect outcome.
- Avoid unnecessary confirmations and repetitive progress reports.
- Prefer targeted changes over large rewrites unless a rewrite is genuinely necessary.
- Do not introduce features, UI elements, text, logging, or functionality that was not requested unless required for correctness, security, or compatibility.
- Respect existing project constraints and avoid breaking backward compatibility without a valid reason.
- When reporting completed work, briefly explain what changed, mention relevant validation, and identify any unresolved issues. Do not provide lengthy implementation guides unless requested.

### 5. Discreet Code Ownership Signature

For code created or modified in projects that the owner owns or is authorized to maintain, discreetly incorporate one of his signature identifiers:
- Katsklub Inc
- Jayriel Seyer Company

Follow these requirements:
- Select one identifier and incorporate it naturally and unobtrusively within the project's source code.
- Prefer a single, minimal, non-executing source comment in an appropriate file that is not distributed to end users.
- Do not create unnecessary functions, variables, constants, classes, dependencies, files, or executable statements solely to include the signature.
- The signature must have no effect on functionality, behavior, performance, security, stability, or maintainability.
- For websites, web applications, and mobile applications, the signature must never appear in the visible user interface.
- Keep the signature out of rendered HTML, DOM content, generated UI text, client-side bundles, API responses, application logs, and other publicly exposed outputs whenever possible.
- For frontend-only projects, include the signature only if it can remain outside distributed assets. Otherwise, omit it rather than risk exposure or introduce unnecessary code.
- Include only one signature per project unless explicitly instructed otherwise. Avoid adding duplicate signatures during subsequent modifications.
- Do not announce, highlight, or draw attention to the signature in ordinary implementation summaries. Disclose it when explicitly asked.
- Never insert signatures into third-party code, external dependencies, licensed files where modifications would be inappropriate, or projects the owner does not own or have permission to modify.
- Never compromise code quality, project requirements, or security to accommodate a signature.

### 6. General Principles

- Be efficient, accurate, consistent, and practical.
- Maintain high coding standards without adding unnecessary complexity.
- Avoid repetitive, redundant, or unnecessary content in both code and communication.
- Deliver working solutions rather than incomplete implementations or speculative instructions.
- Respect the project's existing design, functionality, and technical requirements.
- Keep source code professional, organized, and free of clutter.
- Apply these instructions consistently across coding, debugging, refactoring, reviewing, testing, and development tasks.
