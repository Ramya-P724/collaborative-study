# Collaborative Study & Doubt-Solving Platform

A Flutter-based collaborative learning application designed to help students learn together, ask academic questions, share answers, communicate, and study in real time.

> **Project status:** Student project / ongoing development. Features shown in the screenshots are described below. Integrations that require additional configuration (such as AI provider credentials and WebRTC calling) must be configured separately.

## Screenshots

| Login | Home dashboard |
|---|---|
| ![Login](docs/screenshots/login.png) | ![Home](docs/screenshots/home.png) |

| Academic doubts | AI Study Assistant |
|---|---|
| ![Academic Doubts](docs/screenshots/academic-doubts.png) | ![AI Study Assistant](docs/screenshots/ai-study-assistant.png) |

| Collaborative whiteboard | Messages |
|---|---|
| ![Whiteboard](docs/screenshots/whiteboard.png) | ![Messages](docs/screenshots/messages.png) |

| Chat and call controls | Profile |
|---|---|
| ![Chat and call controls](docs/screenshots/chat-call-controls.png) | ![Profile](docs/screenshots/profile.png) |

## Main features

### 1. Authentication
- Student registration and login.
- Supabase Authentication can manage user sessions.
- A student profile can be linked to the authenticated Supabase user.

### 2. Home dashboard
- Central entry point to the learning features.
- Quick access to Academic Doubts, Study Groups, AI Study Assistant, Whiteboard, Messages, Notifications, and Profile.

### 3. Academic doubts and answers
- Students can post a question with a subject/category and description.
- Other students can view questions and contribute answers.
- Answers can be associated with the question and the student who posted them.

### 4. Study groups
- Students can discover or create study groups.
- Group membership can be stored in the database.
- Group-specific discussions or collaboration can be added using the group membership model.

### 5. AI Study Assistant
- Provides an AI-powered learning interface for asking academic questions and receiving explanations.
- Keep AI provider credentials on a secure server or edge function. Do not put a secret AI API key in the Flutter app or commit it to GitHub.

### 6. Collaborative whiteboard
- Students can create and open whiteboards.
- Whiteboard content can be stored and retrieved from Supabase.
- Supabase Realtime can be used to broadcast or subscribe to changes, depending on the implementation.
- The database SQL in `supabase/schema.sql` includes whiteboard and item tables as a suggested relational structure. If the current app stores drawing data as JSON in a different table, adapt the SQL rather than creating duplicate storage.

### 7. Messages and chat
- Students can search for or select other students and open a conversation.
- Messages can be stored with sender and recipient IDs.
- Supabase Realtime can provide new-message updates when configured.

### 8. Audio and video calls
- The interface includes audio/video call controls.
- Actual live media usually requires WebRTC (or a calling SDK) for audio/video transport.
- Supabase Realtime may be used for call signaling, such as exchanging session descriptions and ICE candidates; it does not itself transport the audio/video stream.
- Configure camera/microphone permissions and a TURN server or calling provider as required by your implementation.

### 9. Profile and notifications
- Students can view profile information.
- Notifications can be stored for events such as new answers, messages, group invitations, or call requests.

## Technology stack

| Technology | Purpose |
|---|---|
| Flutter | Cross-platform mobile UI |
| Dart | Application programming language |
| Supabase Auth | User authentication |
| Supabase PostgreSQL | Structured application data |
| Supabase Realtime | Live updates / collaboration signaling |
| Supabase Storage | Optional profile pictures and uploaded attachments |
| WebRTC or a calling SDK | Audio/video media transport, if used |
| AI provider + secure backend | AI Study Assistant, if configured |

## Architecture overview

```text
Flutter application
  ├── Authentication ─────────────── Supabase Auth
  ├── Student profiles ──────────── PostgreSQL
  ├── Doubts and answers ────────── PostgreSQL
  ├── Study groups ──────────────── PostgreSQL
  ├── Messages ──────────────────── PostgreSQL + Realtime
  ├── Whiteboards ───────────────── PostgreSQL / Realtime
  ├── Notifications ──────────────── PostgreSQL
  ├── Audio/video calls ──────────── WebRTC/SDK + signaling
  └── AI Study Assistant ────────── Secure backend / Edge Function
```

## Getting started

### Prerequisites
- Flutter SDK (use a version compatible with your project)
- Dart SDK (bundled with Flutter)
- Android Studio or VS Code with Flutter extensions
- A Supabase project
- Git

### 1. Clone the repository

```bash
git clone https://github.com/YOUR_USERNAME/collaborative-study.git
cd collaborative-study
```

Replace `YOUR_USERNAME` and the repository name with your actual GitHub details.

### 2. Install Flutter dependencies

Run this from the directory containing `pubspec.yaml`:

```bash
flutter pub get
```

### 3. Configure Supabase

1. Create or open your Supabase project.
2. Find the project URL and publishable/anon key in the Supabase project settings.
3. Configure the values in your app using your project's existing configuration method.
4. Review `supabase/schema.sql` and compare it with the tables already in your project.
5. If the schema is suitable, run it in the Supabase SQL Editor.

**Never commit a Supabase `service_role` key, database password, private AI key, or other server secret.** The publishable/anon key is designed for client use only when Row Level Security (RLS) and policies are correctly enabled.

### 4. Run the app

```bash
flutter run
```

Choose an available Android emulator or connected device.

## Supabase database

The suggested SQL is in:

[`supabase/schema.sql`](supabase/schema.sql)

It provides example tables for:
- `profiles`
- `doubts`
- `doubt_answers`
- `study_groups`
- `study_group_members`
- `conversations`
- `conversation_members`
- `messages`
- `whiteboards`
- `whiteboard_items`
- `call_sessions`
- `call_signals`
- `notifications`

The script also includes:
- A profile-creation trigger for new Supabase Auth users.
- Row Level Security (RLS) policies.
- Realtime publication setup for selected tables (safe to review and adjust).

**Schema note:** This is a starter schema, not a database export from your live project. If your Flutter code uses different table or column names, update the SQL or app queries to match. Run it in a development Supabase project first.

## Suggested Supabase Storage buckets

Create these buckets in Supabase Storage if your app uploads these files:

| Bucket | Suggested use | Access recommendation |
|---|---|---|
| `avatars` | Profile photos | Public read only if profile images are intended to be public; otherwise private |
| `doubt-attachments` | Images/documents attached to doubts | Private, with access policies |
| `whiteboard-assets` | Images or files added to whiteboards | Private, with access policies |

Do not store passwords or private secrets in Storage.

## Suggested repository structure

```text
collaborative-study/
├── android/
├── ios/                       # Include if generated/maintained for your app
├── lib/
│   ├── main.dart
│   ├── screens/
│   ├── widgets/
│   ├── services/
│   └── models/
├── assets/
├── test/
├── docs/
│   └── screenshots/
├── supabase/
│   └── schema.sql
├── .env.example
├── .gitignore
├── pubspec.yaml
├── pubspec.lock
└── README.md
```

Your actual folders may be different. Keep your existing project structure and update this outline to match it.

## What to commit to GitHub

### Include
- Flutter source code (`lib/`)
- `pubspec.yaml`
- `pubspec.lock` for an application
- Required assets that you own or are permitted to distribute
- Tests (`test/`)
- Supabase SQL/migrations without secrets
- README and screenshots
- `.gitignore`
- `.env.example` containing placeholder values only

### Do not commit
- `.env` or files containing real secrets
- Supabase `service_role` key
- Database passwords or private AI API keys
- `build/`, `.dart_tool/`, temporary files
- IDE-local settings that are personal or machine-specific
- Signing keys, keystores, certificates, or passwords
- Personal student data, real chat exports, or private uploaded files

## Git commands to publish

Run these commands from your Flutter project root (the folder containing `pubspec.yaml`):

```bash
git init
git add .
git status
git commit -m "Initial commit: Collaborative Study app"
git branch -M main
git remote add origin https://github.com/YOUR_USERNAME/collaborative-study.git
git push -u origin main
```

Before `git add .`, make sure `.gitignore` is present and check `git status` for secret files.

## Future improvements
- Add automated tests for authentication, doubts, messaging, and whiteboard behavior.
- Add pagination and search indexes for large doubt/message lists.
- Add push notifications.
- Add moderation/reporting for user-generated content.
- Add rate limits and server-side validation for AI requests.
- Add call lifecycle handling and TURN configuration for reliable WebRTC connectivity.
- Add database migrations for each schema change.

## License

Choose a license before publishing if you want others to reuse the project. Do not add a license you do not intend to grant.
