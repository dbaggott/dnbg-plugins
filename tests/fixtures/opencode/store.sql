-- opencode opencode v2.5.1, captured 2026-12-13
CREATE TABLE IF NOT EXISTS `session_v2` (
          `id` text PRIMARY KEY,
          `project_id` text NOT NULL,
          `workspace_id` text,
          `parent_id` text,
          `fork_session_id` text,
          `fork_boundary` text,
          `slug` text NOT NULL,
          `directory` text NOT NULL,
          `path` text,
          `title` text,
          `version` text NOT NULL,
          `share_url` text,
          `summary_additions` integer,
          `summary_deletions` integer,
          `summary_files` integer,
          `summary_diffs` text,
          `metadata` text,
          `cost` real DEFAULT 0 NOT NULL,
          `tokens_input` integer DEFAULT 0 NOT NULL,
          `tokens_output` integer DEFAULT 0 NOT NULL,
          `tokens_reasoning` integer DEFAULT 0 NOT NULL,
          `tokens_cache_read` integer DEFAULT 0 NOT NULL,
          `tokens_cache_write` integer DEFAULT 0 NOT NULL,
          `revert` text,
          `permission` text,
          `agent` text,
          `model` text,
          `time_created` integer NOT NULL,
          `time_updated` integer NOT NULL,
          `time_busy` integer,
          `time_idle` integer,
          `time_viewed` integer,
          `idle_outcome` text,
          `time_compacting` integer,
          `time_archived` integer,
          `time_suspended` integer,
          `resume_attempts` integer DEFAULT 0 NOT NULL
);
CREATE TABLE IF NOT EXISTS `session_message` (
          `id` text PRIMARY KEY,
          `session_id` text NOT NULL,
          `type` text NOT NULL,
          `seq` integer NOT NULL,
          `time_created` integer NOT NULL,
          `time_updated` integer NOT NULL,
          `data` text NOT NULL
);
INSERT INTO session_v2 (id, project_id, parent_id, slug, directory, version, agent,
      tokens_input, tokens_output, tokens_reasoning, tokens_cache_read, tokens_cache_write, time_created, time_updated)
      VALUES ('ses_d8fbfafa4ffeBE2L1xppNbaIBi', 'p', NULL, 's', '/d', 'v', NULL, 6981, 472, 459, 34304, 0, 0, 0);
INSERT INTO session_v2 (id, project_id, parent_id, slug, directory, version, agent,
      tokens_input, tokens_output, tokens_reasoning, tokens_cache_read, tokens_cache_write, time_created, time_updated)
      VALUES ('ses_d8fbf94a7ffexmdtc5smOX0tfh', 'p', 'ses_d8fbfafa4ffeBE2L1xppNbaIBi', 's', '/d', 'v', 'spike-agent', 7534, 81, 75, 7168, 0, 0, 0);
INSERT INTO session_message (id, session_id, type, seq, time_created, time_updated, data)
      VALUES ('msg_270406b6a002LSokjxzZtzXD82', 'ses_d8fbf94a7ffexmdtc5smOX0tfh', 'user', 4, 0, 0, '{}');
INSERT INTO session_message (id, session_id, type, seq, time_created, time_updated, data)
      VALUES ('msg_270406b80001Q73OB7QDe4O83J', 'ses_d8fbf94a7ffexmdtc5smOX0tfh', 'assistant', 5, 0, 0, '{"agent":"spike-agent","tokens":{"input":7276,"output":44,"reasoning":75,"cache":{"read":0,"write":0}}}');
INSERT INTO session_message (id, session_id, type, seq, time_created, time_updated, data)
      VALUES ('msg_27040790b001EThJp40dr3NiTe', 'ses_d8fbf94a7ffexmdtc5smOX0tfh', 'assistant', 15, 0, 0, '{"agent":"spike-agent","tokens":{"input":258,"output":37,"reasoning":0,"cache":{"read":7168,"write":0}}}');
INSERT INTO session_message (id, session_id, type, seq, time_created, time_updated, data)
      VALUES ('msg_270408007001iAwlOC2Na46lS6', 'ses_d8fbf94a7ffexmdtc5smOX0tfh', 'idle', 21, 0, 0, '{}');
INSERT INTO session_message (id, session_id, type, seq, time_created, time_updated, data)
      VALUES ('msg_27040506b001Kro6ahVHC9zBP9', 'ses_d8fbfafa4ffeBE2L1xppNbaIBi', 'user', 5, 0, 0, '{}');
INSERT INTO session_message (id, session_id, type, seq, time_created, time_updated, data)
      VALUES ('msg_2704051a3001nZYzZlzFM6ElhA', 'ses_d8fbfafa4ffeBE2L1xppNbaIBi', 'assistant', 6, 0, 0, '{"agent":"build","tokens":{"input":5655,"output":48,"reasoning":0,"cache":{"read":2048,"write":0}}}');
INSERT INTO session_message (id, session_id, type, seq, time_created, time_updated, data)
      VALUES ('msg_270405cc7001GQIFAoOX6bsCb2', 'ses_d8fbfafa4ffeBE2L1xppNbaIBi', 'assistant', 16, 0, 0, '{"agent":"build","tokens":{"input":104,"output":130,"reasoning":136,"cache":{"read":7680,"write":0}}}');
INSERT INTO session_message (id, session_id, type, seq, time_created, time_updated, data)
      VALUES ('msg_270406c1f001otXWvITG0dviJN', 'ses_d8fbfafa4ffeBE2L1xppNbaIBi', 'assistant', 30, 0, 0, '{"agent":"build","tokens":{"input":500,"output":102,"reasoning":126,"cache":{"read":7680,"write":0}}}');
INSERT INTO session_message (id, session_id, type, seq, time_created, time_updated, data)
      VALUES ('msg_270407cb5001fjx1G60TqGNuYo', 'ses_d8fbfafa4ffeBE2L1xppNbaIBi', 'idle', 38, 0, 0, '{}');
INSERT INTO session_message (id, session_id, type, seq, time_created, time_updated, data)
      VALUES ('msg_270406b6c001i08E1P3uQ78GaF', 'ses_d8fbfafa4ffeBE2L1xppNbaIBi', 'synthetic', 41, 0, 0, '{}');
INSERT INTO session_message (id, session_id, type, seq, time_created, time_updated, data)
      VALUES ('msg_270408011001oLITSm57OlyHHe', 'ses_d8fbfafa4ffeBE2L1xppNbaIBi', 'assistant', 42, 0, 0, '{"agent":"build","tokens":{"input":428,"output":44,"reasoning":0,"cache":{"read":8064,"write":0}}}');
INSERT INTO session_message (id, session_id, type, seq, time_created, time_updated, data)
      VALUES ('msg_2704086f00019kmKfFC0HziwwF', 'ses_d8fbfafa4ffeBE2L1xppNbaIBi', 'assistant', 50, 0, 0, '{"agent":"build","tokens":{"input":118,"output":139,"reasoning":0,"cache":{"read":8448,"write":0}}}');
INSERT INTO session_message (id, session_id, type, seq, time_created, time_updated, data)
      VALUES ('msg_2704092800013W8qTqOOdsP5Je', 'ses_d8fbfafa4ffeBE2L1xppNbaIBi', 'idle', 56, 0, 0, '{}');
