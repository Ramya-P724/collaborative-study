-- One-to-one direct messaging for Collaborative Study.
-- Run in Supabase SQL Editor as a database owner.

create table if not exists public.direct_conversations (
  id uuid primary key default gen_random_uuid(),
  created_by uuid not null references auth.users(id) on delete cascade,
  created_at timestamptz not null default now()
);

create table if not exists public.direct_conversation_members (
  conversation_id uuid not null references public.direct_conversations(id) on delete cascade,
  user_id uuid not null references auth.users(id) on delete cascade,
  joined_at timestamptz not null default now(),
  primary key (conversation_id, user_id)
);

create table if not exists public.direct_messages (
  id uuid primary key default gen_random_uuid(),
  conversation_id uuid not null references public.direct_conversations(id) on delete cascade,
  sender_id uuid not null references auth.users(id) on delete cascade,
  content text not null check (char_length(trim(content)) between 1 and 10000),
  created_at timestamptz not null default now()
);

create index if not exists direct_messages_conversation_created_idx
  on public.direct_messages (conversation_id, created_at);
create index if not exists direct_conversation_members_user_idx
  on public.direct_conversation_members (user_id, conversation_id);

alter table public.direct_conversations enable row level security;
alter table public.direct_conversation_members enable row level security;
alter table public.direct_messages enable row level security;

drop policy if exists direct_conversations_member_select on public.direct_conversations;
create policy direct_conversations_member_select on public.direct_conversations
for select to authenticated using (
  exists (select 1 from public.direct_conversation_members m
          where m.conversation_id = id and m.user_id = (select auth.uid()))
);

drop policy if exists direct_members_self_or_peer_select on public.direct_conversation_members;
create policy direct_members_self_or_peer_select on public.direct_conversation_members
for select to authenticated using (user_id = (select auth.uid()));

drop policy if exists direct_messages_member_select on public.direct_messages;
create policy direct_messages_member_select on public.direct_messages
for select to authenticated using (
  exists (select 1 from public.direct_conversation_members m
          where m.conversation_id = direct_messages.conversation_id
            and m.user_id = (select auth.uid()))
);

drop policy if exists direct_messages_member_insert on public.direct_messages;
create policy direct_messages_member_insert on public.direct_messages
for insert to authenticated with check (
  sender_id = (select auth.uid()) and
  exists (select 1 from public.direct_conversation_members m
          where m.conversation_id = direct_messages.conversation_id
            and m.user_id = (select auth.uid()))
);

-- The function creates/reuses a conversation only between the caller and peer.
-- SECURITY DEFINER is needed so the function can create the two membership rows
-- without exposing a client-side path to add arbitrary members to conversations.
create or replace function public.start_direct_conversation(peer_user_id uuid)
returns uuid
language plpgsql
security definer
set search_path = public, auth
as $$
declare
  caller_id uuid := auth.uid();
  conversation uuid;
begin
  if caller_id is null then raise exception 'You must be signed in'; end if;
  if peer_user_id is null or peer_user_id = caller_id then
    raise exception 'Choose another student';
  end if;
  if not exists (select 1 from auth.users u where u.id = peer_user_id) then
    raise exception 'Student not found';
  end if;

  select mine.conversation_id into conversation
  from public.direct_conversation_members mine
  join public.direct_conversation_members peer
    on peer.conversation_id = mine.conversation_id
  where mine.user_id = caller_id and peer.user_id = peer_user_id
    and (select count(*) from public.direct_conversation_members all_members
         where all_members.conversation_id = mine.conversation_id) = 2
  limit 1;

  if conversation is not null then return conversation; end if;

  insert into public.direct_conversations(created_by) values (caller_id)
  returning id into conversation;
  insert into public.direct_conversation_members(conversation_id, user_id)
  values (conversation, caller_id), (conversation, peer_user_id);
  return conversation;
end;
$$;
revoke all on function public.start_direct_conversation(uuid) from public;
grant execute on function public.start_direct_conversation(uuid) to authenticated;

-- Enable Supabase Realtime events for live direct messages.
do $$ begin
  alter publication supabase_realtime add table public.direct_messages;
exception when duplicate_object then null;
when undefined_object then null;
end $$;
