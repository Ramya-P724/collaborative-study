# One-to-one messages setup

1. Open Supabase Dashboard → SQL Editor.
2. Run `supabase/migrations/202610250001_direct_messages.sql`.
3. Confirm `profiles.id` contains the corresponding Auth user UUIDs and that authenticated users can select `id, full_name, email` from `profiles` (your existing policy reportedly allows this).
4. Run `flutter pub get`, `dart format lib/main.dart lib/screens/direct_messages_screen.dart`, then `flutter analyze`.
5. Sign in with two different student accounts. Open **Messages**, choose a student, and send a message. Open the same conversation in the other account to test realtime updates.

This milestone adds the student directory and direct text messages. Audio/video calls and screen sharing are not active yet; the call buttons intentionally explain that they are a subsequent integration step. Those features need a LiveKit project plus a trusted server/Edge Function to issue access tokens. Never put the LiveKit API secret in Flutter.
