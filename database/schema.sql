-- Collaborative Study & Doubt-Solving Platform
-- Suggested Supabase/PostgreSQL starter schema.
-- IMPORTANT: Compare with your existing app tables before running.
-- Run in a DEVELOPMENT Supabase project first.

create extension if not exists pgcrypto;

-- ---------------------------------------------------------
-- Student profiles (linked to Supabase Auth)
-- ---------------------------------------------------------
create table if not exists public.profiles (
  id uuid primary key references auth.users(id) on delete cascade,
  full_name text not null default '',
  email text,
  avatar_url text,
  bio text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create or replace function public.handle_new_user()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  insert into public.profiles (id, full_name, email)
  values (
    new.id,
    coalesce(new.raw_user_meta_data ->> 'full_name', ''),
    new.email
  )
  on conflict (id) do nothing;
  return new;
end;
$$;

drop trigger if exists on_auth_user_created on auth.users;
create trigger on_auth_user_created
after insert on auth.users
for each row execute procedure public.handle_new_user();

-- ---------------------------------------------------------
-- Academic doubts and answers
-- ---------------------------------------------------------
create table if not exists public.doubts (
  id uuid primary key default gen_random_uuid(),
  author_id uuid not null references public.profiles(id) on delete cascade,
  subject text not null default 'General',
  title text not null,
  description text not null,
  attachment_url text,
  status text not null default 'open'
    check (status in ('open', 'answered', 'closed')),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table if not exists public.doubt_answers (
  id uuid primary key default gen_random_uuid(),
  doubt_id uuid not null references public.doubts(id) on delete cascade,
  author_id uuid not null references public.profiles(id) on delete cascade,
  answer text not null,
  is_accepted boolean not null default false,
  created_at timestamptz not null default now()
);

create index if not exists doubts_created_at_idx on public.doubts(created_at desc);
create index if not exists doubts_subject_idx on public.doubts(subject);
create index if not exists doubt_answers_doubt_id_idx on public.doubt_answers(doubt_id);

-- ---------------------------------------------------------
-- Study groups
-- ---------------------------------------------------------
create table if not exists public.study_groups (
  id uuid primary key default gen_random_uuid(),
  created_by uuid not null references public.profiles(id) on delete cascade,
  name text not null,
  description text,
  subject text,
  is_private boolean not null default false,
  created_at timestamptz not null default now()
);

create table if not exists public.study_group_members (
  group_id uuid not null references public.study_groups(id) on delete cascade,
  user_id uuid not null references public.profiles(id) on delete cascade,
  role text not null default 'member' check (role in ('owner', 'member')),
  joined_at timestamptz not null default now(),
  primary key (group_id, user_id)
);

create index if not exists study_groups_created_at_idx on public.study_groups(created_at desc);

-- ---------------------------------------------------------
-- One-to-one conversations and messages
-- ---------------------------------------------------------
create table if not exists public.conversations (
  id uuid primary key default gen_random_uuid(),
  created_at timestamptz not null default now()
);

create table if not exists public.conversation_members (
  conversation_id uuid not null references public.conversations(id) on delete cascade,
  user_id uuid not null references public.profiles(id) on delete cascade,
  joined_at timestamptz not null default now(),
  primary key (conversation_id, user_id)
);

create table if not exists public.messages (
  id uuid primary key default gen_random_uuid(),
  conversation_id uuid not null references public.conversations(id) on delete cascade,
  sender_id uuid not null references public.profiles(id) on delete cascade,
  body text not null,
  attachment_url text,
  created_at timestamptz not null default now(),
  read_at timestamptz
);

create index if not exists messages_conversation_created_idx
  on public.messages(conversation_id, created_at desc);

-- ---------------------------------------------------------
-- Whiteboards and stored drawing/text items
-- ---------------------------------------------------------
create table if not exists public.whiteboards (
  id uuid primary key default gen_random_uuid(),
  owner_id uuid not null references public.profiles(id) on delete cascade,
  title text not null default 'Untitled whiteboard',
  is_shared boolean not null default true,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table if not exists public.whiteboard_items (
  id uuid primary key default gen_random_uuid(),
  whiteboard_id uuid not null references public.whiteboards(id) on delete cascade,
  author_id uuid not null references public.profiles(id) on delete cascade,
  item_data jsonb not null default '{}'::jsonb,
  z_index integer not null default 0,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create index if not exists whiteboard_items_board_idx
  on public.whiteboard_items(whiteboard_id, z_index);

-- ---------------------------------------------------------
-- Audio/video call records and signaling
-- Actual media is carried by WebRTC / a calling SDK, not SQL.
-- ---------------------------------------------------------
create table if not exists public.call_sessions (
  id uuid primary key default gen_random_uuid(),
  conversation_id uuid references public.conversations(id) on delete set null,
  caller_id uuid not null references public.profiles(id) on delete cascade,
  callee_id uuid not null references public.profiles(id) on delete cascade,
  call_type text not null check (call_type in ('audio', 'video')),
  status text not null default 'ringing'
    check (status in ('ringing', 'accepted', 'rejected', 'ended', 'missed')),
  started_at timestamptz not null default now(),
  ended_at timestamptz
);

create table if not exists public.call_signals (
  id uuid primary key default gen_random_uuid(),
  call_id uuid not null references public.call_sessions(id) on delete cascade,
  sender_id uuid not null references public.profiles(id) on delete cascade,
  signal_type text not null check (signal_type in ('offer', 'answer', 'ice', 'hangup')),
  payload jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default now()
);

create index if not exists call_signals_call_created_idx
  on public.call_signals(call_id, created_at);

-- ---------------------------------------------------------
-- Notifications
-- ---------------------------------------------------------
create table if not exists public.notifications (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references public.profiles(id) on delete cascade,
  title text not null,
  body text,
  notification_type text not null default 'general',
  related_id uuid,
  is_read boolean not null default false,
  created_at timestamptz not null default now()
);

create index if not exists notifications_user_created_idx
  on public.notifications(user_id, created_at desc);

-- ---------------------------------------------------------
-- Enable Row Level Security
-- ---------------------------------------------------------
alter table public.profiles enable row level security;
alter table public.doubts enable row level security;
alter table public.doubt_answers enable row level security;
alter table public.study_groups enable row level security;
alter table public.study_group_members enable row level security;
alter table public.conversations enable row level security;
alter table public.conversation_members enable row level security;
alter table public.messages enable row level security;
alter table public.whiteboards enable row level security;
alter table public.whiteboard_items enable row level security;
alter table public.call_sessions enable row level security;
alter table public.call_signals enable row level security;
alter table public.notifications enable row level security;

-- Profiles: signed-in students can read profiles; users edit only themselves.
drop policy if exists "Profiles readable by authenticated users" on public.profiles;
create policy "Profiles readable by authenticated users"
on public.profiles for select to authenticated using (true);

drop policy if exists "Users update own profile" on public.profiles;
create policy "Users update own profile"
on public.profiles for update to authenticated
using (id = auth.uid()) with check (id = auth.uid());

-- Doubts: visible to authenticated students; author creates/updates/deletes own.
drop policy if exists "Authenticated users read doubts" on public.doubts;
create policy "Authenticated users read doubts"
on public.doubts for select to authenticated using (true);

drop policy if exists "Users create own doubts" on public.doubts;
create policy "Users create own doubts"
on public.doubts for insert to authenticated with check (author_id = auth.uid());

drop policy if exists "Authors update own doubts" on public.doubts;
create policy "Authors update own doubts"
on public.doubts for update to authenticated
using (author_id = auth.uid()) with check (author_id = auth.uid());

drop policy if exists "Authors delete own doubts" on public.doubts;
create policy "Authors delete own doubts"
on public.doubts for delete to authenticated using (author_id = auth.uid());

-- Answers: authenticated users can read and add answers; authors can edit/delete theirs.
drop policy if exists "Authenticated users read answers" on public.doubt_answers;
create policy "Authenticated users read answers"
on public.doubt_answers for select to authenticated using (true);

drop policy if exists "Users create own answers" on public.doubt_answers;
create policy "Users create own answers"
on public.doubt_answers for insert to authenticated with check (author_id = auth.uid());

drop policy if exists "Authors update own answers" on public.doubt_answers;
create policy "Authors update own answers"
on public.doubt_answers for update to authenticated
using (author_id = auth.uid()) with check (author_id = auth.uid());

drop policy if exists "Authors delete own answers" on public.doubt_answers;
create policy "Authors delete own answers"
on public.doubt_answers for delete to authenticated using (author_id = auth.uid());

-- Study groups: public groups visible to authenticated users; private groups visible to members.
drop policy if exists "Read accessible study groups" on public.study_groups;
create policy "Read accessible study groups"
on public.study_groups for select to authenticated
using (
  not is_private or created_by = auth.uid()
  or exists (
    select 1 from public.study_group_members gm
    where gm.group_id = id and gm.user_id = auth.uid()
  )
);

drop policy if exists "Users create study groups" on public.study_groups;
create policy "Users create study groups"
on public.study_groups for insert to authenticated with check (created_by = auth.uid());

drop policy if exists "Group creator updates group" on public.study_groups;
create policy "Group creator updates group"
on public.study_groups for update to authenticated
using (created_by = auth.uid()) with check (created_by = auth.uid());

drop policy if exists "Group creator deletes group" on public.study_groups;
create policy "Group creator deletes group"
on public.study_groups for delete to authenticated using (created_by = auth.uid());

drop policy if exists "Read group memberships" on public.study_group_members;
create policy "Read group memberships"
on public.study_group_members for select to authenticated
using (
  user_id = auth.uid()
  or exists (
    select 1 from public.study_group_members gm
    where gm.group_id = study_group_members.group_id and gm.user_id = auth.uid()
  )
);

drop policy if exists "Users join groups as themselves" on public.study_group_members;
create policy "Users join groups as themselves"
on public.study_group_members for insert to authenticated
with check (user_id = auth.uid());

drop policy if exists "Users leave groups themselves" on public.study_group_members;
create policy "Users leave groups themselves"
on public.study_group_members for delete to authenticated using (user_id = auth.uid());

-- Conversation access helper policies use membership.
drop policy if exists "Members read conversations" on public.conversations;
create policy "Members read conversations"
on public.conversations for select to authenticated
using (exists (
  select 1 from public.conversation_members cm
  where cm.conversation_id = id and cm.user_id = auth.uid()
));

drop policy if exists "Authenticated users create conversations" on public.conversations;
create policy "Authenticated users create conversations"
on public.conversations for insert to authenticated with check (true);

drop policy if exists "Members read conversation membership" on public.conversation_members;
create policy "Members read conversation membership"
on public.conversation_members for select to authenticated
using (
  user_id = auth.uid()
  or exists (
    select 1 from public.conversation_members cm
    where cm.conversation_id = conversation_members.conversation_id
      and cm.user_id = auth.uid()
  )
);

drop policy if exists "Users add themselves to conversation" on public.conversation_members;
create policy "Users add themselves to conversation"
on public.conversation_members for insert to authenticated
with check (user_id = auth.uid());

drop policy if exists "Users remove themselves from conversation" on public.conversation_members;
create policy "Users remove themselves from conversation"
on public.conversation_members for delete to authenticated using (user_id = auth.uid());

drop policy if exists "Conversation members read messages" on public.messages;
create policy "Conversation members read messages"
on public.messages for select to authenticated
using (exists (
  select 1 from public.conversation_members cm
  where cm.conversation_id = messages.conversation_id and cm.user_id = auth.uid()
));

drop policy if exists "Members send messages as themselves" on public.messages;
create policy "Members send messages as themselves"
on public.messages for insert to authenticated
with check (
  sender_id = auth.uid()
  and exists (
    select 1 from public.conversation_members cm
    where cm.conversation_id = messages.conversation_id and cm.user_id = auth.uid()
  )
);

drop policy if exists "Sender updates own messages" on public.messages;
create policy "Sender updates own messages"
on public.messages for update to authenticated
using (sender_id = auth.uid()) with check (sender_id = auth.uid());

drop policy if exists "Sender deletes own messages" on public.messages;
create policy "Sender deletes own messages"
on public.messages for delete to authenticated using (sender_id = auth.uid());

-- Whiteboards: owner or authenticated users when shared.
drop policy if exists "Read shared or owned whiteboards" on public.whiteboards;
create policy "Read shared or owned whiteboards"
on public.whiteboards for select to authenticated
using (is_shared or owner_id = auth.uid());

drop policy if exists "Users create own whiteboards" on public.whiteboards;
create policy "Users create own whiteboards"
on public.whiteboards for insert to authenticated with check (owner_id = auth.uid());

drop policy if exists "Owners update whiteboards" on public.whiteboards;
create policy "Owners update whiteboards"
on public.whiteboards for update to authenticated
using (owner_id = auth.uid()) with check (owner_id = auth.uid());

drop policy if exists "Owners delete whiteboards" on public.whiteboards;
create policy "Owners delete whiteboards"
on public.whiteboards for delete to authenticated using (owner_id = auth.uid());

drop policy if exists "Read items on accessible whiteboards" on public.whiteboard_items;
create policy "Read items on accessible whiteboards"
on public.whiteboard_items for select to authenticated
using (exists (
  select 1 from public.whiteboards wb
  where wb.id = whiteboard_items.whiteboard_id
    and (wb.is_shared or wb.owner_id = auth.uid())
));

drop policy if exists "Users add items to accessible whiteboards" on public.whiteboard_items;
create policy "Users add items to accessible whiteboards"
on public.whiteboard_items for insert to authenticated
with check (
  author_id = auth.uid()
  and exists (
    select 1 from public.whiteboards wb
    where wb.id = whiteboard_items.whiteboard_id
      and (wb.is_shared or wb.owner_id = auth.uid())
  )
);

drop policy if exists "Authors update own whiteboard items" on public.whiteboard_items;
create policy "Authors update own whiteboard items"
on public.whiteboard_items for update to authenticated
using (author_id = auth.uid()) with check (author_id = auth.uid());

drop policy if exists "Authors delete own whiteboard items" on public.whiteboard_items;
create policy "Authors delete own whiteboard items"
on public.whiteboard_items for delete to authenticated using (author_id = auth.uid());

-- Call sessions/signals: only caller or callee may access.
drop policy if exists "Participants read call sessions" on public.call_sessions;
create policy "Participants read call sessions"
on public.call_sessions for select to authenticated
using (caller_id = auth.uid() or callee_id = auth.uid());

drop policy if exists "Caller creates call session" on public.call_sessions;
create policy "Caller creates call session"
on public.call_sessions for insert to authenticated with check (caller_id = auth.uid());

drop policy if exists "Participants update call session" on public.call_sessions;
create policy "Participants update call session"
on public.call_sessions for update to authenticated
using (caller_id = auth.uid() or callee_id = auth.uid())
with check (caller_id = auth.uid() or callee_id = auth.uid());

drop policy if exists "Participants read call signals" on public.call_signals;
create policy "Participants read call signals"
on public.call_signals for select to authenticated
using (exists (
  select 1 from public.call_sessions cs
  where cs.id = call_signals.call_id
    and (cs.caller_id = auth.uid() or cs.callee_id = auth.uid())
));

drop policy if exists "Participants send call signals" on public.call_signals;
create policy "Participants send call signals"
on public.call_signals for insert to authenticated
with check (
  sender_id = auth.uid()
  and exists (
    select 1 from public.call_sessions cs
    where cs.id = call_signals.call_id
      and (cs.caller_id = auth.uid() or cs.callee_id = auth.uid())
  )
);

-- Notifications: each user can read/update/delete their own.
drop policy if exists "Users read own notifications" on public.notifications;
create policy "Users read own notifications"
on public.notifications for select to authenticated using (user_id = auth.uid());

drop policy if exists "Users update own notifications" on public.notifications;
create policy "Users update own notifications"
on public.notifications for update to authenticated
using (user_id = auth.uid()) with check (user_id = auth.uid());

drop policy if exists "Users delete own notifications" on public.notifications;
create policy "Users delete own notifications"
on public.notifications for delete to authenticated using (user_id = auth.uid());

-- Realtime publication (check your project publication first; remove duplicates if needed).
do $$
begin
  if exists (select 1 from pg_publication where pubname = 'supabase_realtime') then
    begin alter publication supabase_realtime add table public.messages;
    exception when duplicate_object then null; end;
    begin alter publication supabase_realtime add table public.whiteboard_items;
    exception when duplicate_object then null; end;
    begin alter publication supabase_realtime add table public.call_signals;
    exception when duplicate_object then null; end;
    begin alter publication supabase_realtime add table public.notifications;
    exception when duplicate_object then null; end;
  end if;
end $$;
