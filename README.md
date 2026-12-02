# 📚 Collaborative Study & Doubt-Solving Platform

<p align="center">
  <img src="https://img.shields.io/badge/Flutter-Mobile%20Development-02569B?logo=flutter&logoColor=white" alt="Flutter" />
  <img src="https://img.shields.io/badge/Dart-Programming%20Language-0175C2?logo=dart&logoColor=white" alt="Dart" />
  <img src="https://img.shields.io/badge/Supabase-Backend%20as%20a%20Service-3FCF8E?logo=supabase&logoColor=white" alt="Supabase" />
  <img src="https://img.shields.io/badge/Status-In%20Development-orange" alt="Project Status" />
</p>

<p align="center">
  <strong>Learn together. Share knowledge. Solve doubts.</strong>
</p>

---

## 🌟 About the Project

**Collaborative Study & Doubt-Solving Platform** is a Flutter-based mobile application designed to make learning more interactive, accessible, and collaborative.

The platform helps students connect with fellow learners, ask academic questions, share knowledge, participate in study groups, and collaborate through digital learning tools.

It combines academic doubt-solving, communication, and collaborative learning into a single application.

> 🎯 **Project Goal:** To create a digital learning environment where students can learn from each other, collaborate in real time, and make their academic journey easier.

**Project status:** Student project / ongoing development.

---

## 📸 Application Screenshots

Explore the different screens of the application.

| Login | Home Dashboard |
|:---:|:---:|
| ![Login](docs/screenshots/login.png) | ![Home Dashboard](docs/screenshots/home.png) |

| Academic Doubts | AI Study Assistant |
|:---:|:---:|
| ![Academic Doubts](docs/screenshots/academic_doubts.png) | ![AI Study Assistant](docs/screenshots/ai_study_assistant.png) |

| Collaborative Whiteboard | Messages |
|:---:|:---:|
| ![Whiteboard](docs/screenshots/whiteboard.png) | ![Messages](docs/screenshots/messages.png) |

---

## ✨ Main Features

### 🔐 Authentication
- Student registration and login
- Supabase Authentication for user sessions
- Student profiles linked to authenticated users

### 🏠 Home Dashboard
- Centralized access to learning features
- Quick navigation to doubts, study groups, messages, and other sections
- Organized learning experience

### ❓ Academic Doubts & Answers
- Post academic questions with subject or category
- View questions posted by other students
- Share answers and explanations
- Connect answers with their respective questions and users

### 👥 Study Groups
- Create or discover study groups
- Support group membership
- Enable students to learn and collaborate together

### 🤖 AI Study Assistant
- AI-powered interface for academic questions
- Get explanations and learning assistance
- Designed to support students during their studies

AI provider credentials and backend integration must be configured separately.

### 🖊️ Collaborative Whiteboard
- Create and open digital whiteboards
- Draw and organize ideas visually
- Store and retrieve whiteboard content using Supabase
- Support real-time collaboration when configured

### 💬 Messaging
- Select students and open conversations
- Send and store messages
- Support real-time message updates through Supabase Realtime when configured

### 📞 Audio & Video Calls
- Audio and video call interface
- WebRTC or a calling SDK can provide live media transport
- Supabase Realtime can be used for call signaling

Actual calling functionality requires appropriate media transport, signaling, permissions, and network configuration.

### 👤 Profiles & Notifications
- View student profile information
- Support notifications for messages, answers, invitations, and other events

---

## 🛠️ Technology Stack

| Technology | Purpose |
|---|---|
| Flutter | Cross-platform mobile application |
| Dart | Application programming language |
| Supabase Auth | User authentication |
| Supabase PostgreSQL | Database and structured application data |
| Supabase Realtime | Live updates and collaboration signaling |
| Supabase Storage | Profile images and file attachments |
| WebRTC / Calling SDK | Audio and video media transport, if implemented |
| AI Provider + Secure Backend | AI Study Assistant, if configured |

---

## 🏗️ Application Architecture

The application uses Flutter for the mobile interface and Supabase for backend services.

```text
              ┌──────────────────────────┐
              │   Flutter Application   │
              └────────────┬─────────────┘
                           │
          ┌────────────────┼─────────────────┐
          │                │                 │
          ▼                ▼                 ▼
   Supabase Auth      PostgreSQL       Supabase
   Authentication     Database         Realtime
          │                │                 │
          ▼                ▼                 ▼
      Students        App Data        Live Updates
                      ├── Doubts
                      ├── Answers
                      ├── Groups
                      ├── Messages
                      ├── Whiteboards
                      └── Notifications

          ┌────────────────────────────────┐
          │ Additional Integrations       │
          ├── AI Provider + Secure Backend│
          └── WebRTC / Calling SDK        │
          └────────────────────────────────┘
```

---

## 🚀 Getting Started

Follow these steps to run the project locally.

### Prerequisites

Make sure you have installed:

- [Flutter SDK](https://docs.flutter.dev/get-started/install)
- [Dart SDK](https://dart.dev/get-dart)
- [Android Studio](https://developer.android.com/studio) or VS Code
- Git
- A Supabase project

### 1. Clone the Repository

```bash
git clone https://github.com/Ramya-P724/collaborative-study.git
```

Navigate to the project directory:

```bash
cd collaborative-study
```

### 2. Install Dependencies

Run the following command from the directory containing `pubspec.yaml`:

```bash
flutter pub get
```

### 3. Configure Supabase

1. Create or open your Supabase project.
2. Find your project URL and publishable/anon key in the Supabase project settings.
3. Configure these values using the configuration method already used by your application.
4. Review the SQL file in `supabase/schema.sql`.
5. Compare the suggested schema with your existing database tables before running it.

**Security reminder:** Never commit a Supabase `service_role` key, database password, or private AI API key.

The Supabase publishable/anon key is intended for client-side use when Row Level Security (RLS) and appropriate policies are enabled.

### 4. Run the Application

```bash
flutter run
```

Select an available Android emulator or connect your Android device.

---

## 🗄️ Supabase Database

The repository includes a suggested database schema:

📄 [`supabase/schema.sql`](supabase/schema.sql)

The starter schema provides examples for:

- Profiles
- Academic doubts
- Doubt answers
- Study groups
- Group memberships
- Conversations
- Conversation members
- Messages
- Whiteboards
- Whiteboard items
- Call sessions
- Call signals
- Notifications

The SQL also includes example Row Level Security policies and a profile-creation trigger.

> **Important:** This is a suggested starter schema, not an export of the live database. Review and adapt the SQL to match the table names and structure used by your Flutter application. Test it in a development project before applying it to a production database.

---

## 🗂️ Suggested Storage Buckets

If your application supports file uploads, consider these Supabase Storage buckets:

| Bucket | Purpose |
|---|---|
| `avatars` | Student profile pictures |
| `doubt-attachments` | Images or documents attached to questions |
| `whiteboard-assets` | Images and files used in whiteboards |

Use appropriate access policies. Keep private student files in private buckets.

---

## 📁 Project Structure

A typical Flutter project structure may look like this:

```text
collaborative-study/
│
├── android/
├── ios/
├── lib/
│   ├── main.dart
│   ├── screens/
│   ├── widgets/
│   ├── services/
│   └── models/
│
├── assets/
├── test/
│
├── docs/
│   └── screenshots/
│
├── supabase/
│   └── schema.sql
│
├── .env.example
├── .gitignore
├── pubspec.yaml
├── pubspec.lock
└── README.md
```

Your actual folder structure may differ. Keep your existing project structure and update this outline as needed.

---

## 🔒 Security & Repository Guidelines

### Files to Include

- Flutter source code
- `pubspec.yaml`
- `pubspec.lock`
- Required application assets
- Tests
- Supabase SQL or migrations without secrets
- README and screenshots
- `.gitignore`
- `.env.example` with placeholder values only

### Files to Keep Private

- `.env` files containing real secrets
- Supabase `service_role` keys
- Database passwords
- Private AI API keys
- Signing keys and keystores
- Personal student information
- Private chat exports
- Temporary build files

---

## 🔮 Future Improvements

Some possible improvements for future development:

- Automated tests for authentication and core features
- Improved search and pagination for doubts and messages
- Push notifications
- User reporting and content moderation
- Server-side validation and rate limits for AI requests
- Reliable WebRTC calling with TURN configuration
- Database migrations and versioned schema updates
- Improved performance and user experience

---

## 👨‍💻 Developer

**Developed as a student project using Flutter, Dart, and Supabase.**

This project focuses on applying mobile application development, backend integration, database management, and collaborative learning concepts in a practical application.

---

## 📄 License

A license has not yet been selected.

Choose an appropriate license before allowing others to reuse or distribute the project.
