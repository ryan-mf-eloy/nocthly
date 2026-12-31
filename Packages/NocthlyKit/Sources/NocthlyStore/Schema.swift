import Foundation
import GRDB

/// Released migrations never change. Add a new one instead.
enum Schema {
    /// The last migration that the code depends on. Those after it only clean up.
    static let required = "6"

    static var migrator: DatabaseMigrator {
        var migrator = DatabaseMigrator()
        migrator.registerMigration("1") { try $0.execute(sql: version1) }
        migrator.registerMigration("2") { try $0.execute(sql: version2) }
        // Before the next one, which may never end where an index is damaged, and must not keep this from existing.
        migrator.registerMigration("4") { try $0.execute(sql: version4) }
        migrator.registerMigration("5") { db in
            // Some builds from before the release had it in the one above.
            guard try !db.columns(in: "conversation").contains(where: { $0.name == "hasNotes" }) else { return }
            // Nobody knows it of the conversations from before.
            try db.execute(sql: "ALTER TABLE conversation ADD COLUMN hasNotes INTEGER NOT NULL DEFAULT 1")
        }
        migrator.registerMigration("6") { try $0.execute(sql: version6) }
        // Until here, what was deleted stayed in the search tables. Once: from here on each deletion does it.
        migrator.registerMigration("3") { db in
            for index in ["note_search", "segment_search"] { try NocthlyDatabase.forgetWords(in: index, db) }
        }
        return migrator
    }

    // Dates are seconds since 2001 (`timeIntervalSinceReferenceDate`), so they come back exactly as saved.
    // `pk` keeps insertion order and gives the search tables a row number that survives VACUUM.
    private static let version1 = """
        CREATE TABLE note (
            pk INTEGER PRIMARY KEY,
            id BLOB NOT NULL UNIQUE,
            isPinned INTEGER NOT NULL,
            createdAt REAL NOT NULL,
            updatedAt REAL NOT NULL,
            meetingID BLOB,
            body TEXT NOT NULL,
            -- Derived from the body, for searching.
            title TEXT NOT NULL,
            text TEXT NOT NULL,
            links TEXT NOT NULL
        );
        CREATE INDEX note_order ON note(isPinned DESC, updatedAt DESC);
        CREATE INDEX note_meeting ON note(meetingID) WHERE meetingID IS NOT NULL;
        CREATE VIRTUAL TABLE note_search USING fts5(
            title, text, links, content='note', content_rowid='pk',
            tokenize='unicode61 remove_diacritics 2', prefix='1 2 3'
        );
        CREATE TRIGGER note_inserted AFTER INSERT ON note BEGIN
            INSERT INTO note_search(rowid, title, text, links) VALUES (new.pk, new.title, new.text, new.links);
        END;
        CREATE TRIGGER note_deleted AFTER DELETE ON note BEGIN
            INSERT INTO note_search(note_search, rowid, title, text, links)
            VALUES ('delete', old.pk, old.title, old.text, old.links);
        END;
        CREATE TRIGGER note_updated AFTER UPDATE OF title, text, links ON note
        WHEN old.title <> new.title OR old.text <> new.text OR old.links <> new.links BEGIN
            INSERT INTO note_search(note_search, rowid, title, text, links)
            VALUES ('delete', old.pk, old.title, old.text, old.links);
            INSERT INTO note_search(rowid, title, text, links) VALUES (new.pk, new.title, new.text, new.links);
        END;

        CREATE TABLE conversation (
            pk INTEGER PRIMARY KEY,
            id BLOB NOT NULL UNIQUE,
            title TEXT NOT NULL,
            createdAt REAL NOT NULL,
            updatedAt REAL NOT NULL,
            model TEXT,
            backendSessionID TEXT
        );
        CREATE INDEX conversation_order ON conversation(updatedAt DESC);
        CREATE TABLE message (
            pk INTEGER PRIMARY KEY,
            conversationID BLOB NOT NULL REFERENCES conversation(id) ON DELETE CASCADE,
            id BLOB NOT NULL,
            role TEXT NOT NULL,
            createdAt REAL NOT NULL,
            model TEXT,
            parts TEXT NOT NULL,
            UNIQUE (conversationID, id)
        );
        CREATE INDEX message_order ON message(conversationID);

        CREATE TABLE meeting (
            pk INTEGER PRIMARY KEY,
            id BLOB NOT NULL UNIQUE,
            title TEXT NOT NULL,
            appName TEXT NOT NULL,
            startedAt REAL NOT NULL,
            endedAt REAL,
            attendees TEXT NOT NULL,
            calendarEventID TEXT,
            summary TEXT NOT NULL
        );
        CREATE INDEX meeting_order ON meeting(startedAt DESC);
        CREATE TABLE segment (
            pk INTEGER PRIMARY KEY,
            meetingID BLOB NOT NULL REFERENCES meeting(id) ON DELETE CASCADE,
            id BLOB NOT NULL,
            source TEXT NOT NULL,
            speaker TEXT,
            start REAL NOT NULL,
            end REAL NOT NULL,
            text TEXT NOT NULL,
            UNIQUE (meetingID, id)
        );
        CREATE INDEX segment_order ON segment(meetingID, start);
        CREATE VIRTUAL TABLE segment_search USING fts5(
            text, content='segment', content_rowid='pk',
            tokenize='unicode61 remove_diacritics 2', prefix='1 2 3'
        );
        CREATE TRIGGER segment_inserted AFTER INSERT ON segment BEGIN
            INSERT INTO segment_search(rowid, text) VALUES (new.pk, new.text);
        END;
        CREATE TRIGGER segment_deleted AFTER DELETE ON segment BEGIN
            INSERT INTO segment_search(segment_search, rowid, text) VALUES ('delete', old.pk, old.text);
        END;
        CREATE TRIGGER segment_updated AFTER UPDATE OF text ON segment WHEN old.text <> new.text BEGIN
            INSERT INTO segment_search(segment_search, rowid, text) VALUES ('delete', old.pk, old.text);
            INSERT INTO segment_search(rowid, text) VALUES (new.pk, new.text);
        END;
        CREATE TABLE insight (
            pk INTEGER PRIMARY KEY,
            meetingID BLOB NOT NULL REFERENCES meeting(id) ON DELETE CASCADE,
            id BLOB NOT NULL,
            kind TEXT NOT NULL,
            text TEXT NOT NULL,
            detail TEXT,
            owner TEXT,
            time REAL NOT NULL,
            sources TEXT NOT NULL,
            isDone INTEGER NOT NULL,
            UNIQUE (meetingID, id)
        );
        CREATE TABLE shot (
            pk INTEGER PRIMARY KEY,
            meetingID BLOB NOT NULL REFERENCES meeting(id) ON DELETE CASCADE,
            id BLOB NOT NULL,
            fileName TEXT NOT NULL,
            time REAL NOT NULL,
            recognizedText TEXT NOT NULL,
            UNIQUE (meetingID, id)
        );

        CREATE TABLE capture (
            pk INTEGER PRIMARY KEY,
            id BLOB NOT NULL UNIQUE,
            kind TEXT NOT NULL,
            path TEXT NOT NULL,
            createdAt REAL NOT NULL,
            pixelWidth INTEGER NOT NULL,
            pixelHeight INTEGER NOT NULL,
            duration REAL,
            recognizedText TEXT NOT NULL
        );
        CREATE INDEX capture_order ON capture(createdAt DESC);

        CREATE TABLE connection (
            pk INTEGER PRIMARY KEY,
            id BLOB NOT NULL UNIQUE,
            name TEXT NOT NULL,
            catalogID TEXT,
            transport TEXT NOT NULL,
            auth TEXT NOT NULL,
            isEnabled INTEGER NOT NULL,
            policies TEXT NOT NULL
        );

        -- What the mirror folder and the notes last agreed on. Outlives the note, so its file can be removed.
        CREATE TABLE mirrored_note (
            folder TEXT NOT NULL,
            noteID BLOB NOT NULL,
            path TEXT NOT NULL,
            baseName TEXT NOT NULL,
            fingerprint INTEGER NOT NULL,
            isOurs INTEGER NOT NULL,
            copies TEXT NOT NULL,
            PRIMARY KEY (folder, noteID)
        ) WITHOUT ROWID;
        """

    // A search table of its own, because what was copied is never mixed with what was written.
    private static let version2 = """
        CREATE TABLE project (
            pk INTEGER PRIMARY KEY,
            id BLOB NOT NULL UNIQUE,
            name TEXT NOT NULL,
            symbol TEXT NOT NULL,
            colorHex TEXT NOT NULL,
            context TEXT NOT NULL,
            connections TEXT,
            isArchived INTEGER NOT NULL,
            createdAt REAL NOT NULL,
            updatedAt REAL NOT NULL
        );
        ALTER TABLE note ADD COLUMN projectID BLOB REFERENCES project(id) ON DELETE SET NULL;
        ALTER TABLE meeting ADD COLUMN projectID BLOB REFERENCES project(id) ON DELETE SET NULL;
        ALTER TABLE conversation ADD COLUMN projectID BLOB REFERENCES project(id) ON DELETE SET NULL;
        CREATE INDEX note_project ON note(projectID, updatedAt DESC) WHERE projectID IS NOT NULL;
        CREATE INDEX meeting_project ON meeting(projectID, startedAt DESC) WHERE projectID IS NOT NULL;
        CREATE INDEX conversation_project ON conversation(projectID, updatedAt DESC) WHERE projectID IS NOT NULL;

        -- What the list of meetings tells about each one, without its transcript.
        CREATE INDEX insight_open ON insight(meetingID, kind, isDone);
        CREATE INDEX segment_voice ON segment(meetingID, source, speaker, start) WHERE speaker IS NOT NULL;

        CREATE TABLE clip (
            pk INTEGER PRIMARY KEY,
            id BLOB NOT NULL UNIQUE,
            kind TEXT NOT NULL,
            text TEXT NOT NULL,
            title TEXT,
            sourceID TEXT,
            sourceName TEXT,
            copiedAt REAL NOT NULL,
            isPinned INTEGER NOT NULL,
            hasFormatting INTEGER NOT NULL,
            pixelWidth INTEGER,
            pixelHeight INTEGER,
            byteCount INTEGER NOT NULL,
            -- Of the payload, to find the same thing copied again.
            fingerprint TEXT NOT NULL UNIQUE,
            -- What is small enough to live here. The rest is a file in Clips/<id>.
            payload BLOB
        );
        -- Read backwards, which also puts the row numbers in the order of the list.
        CREATE INDEX clip_order ON clip(isPinned, copiedAt);
        CREATE INDEX clip_kind ON clip(kind, isPinned, copiedAt);
        CREATE VIRTUAL TABLE clip_search USING fts5(
            text, title, sourceName, content='clip', content_rowid='pk',
            tokenize='unicode61 remove_diacritics 2', prefix='1 2 3'
        );
        CREATE TRIGGER clip_inserted AFTER INSERT ON clip BEGIN
            INSERT INTO clip_search(rowid, text, title, sourceName) VALUES (new.pk, new.text, new.title, new.sourceName);
        END;
        CREATE TRIGGER clip_deleted AFTER DELETE ON clip BEGIN
            INSERT INTO clip_search(clip_search, rowid, text, title, sourceName)
            VALUES ('delete', old.pk, old.text, old.title, old.sourceName);
        END;
        CREATE TRIGGER clip_updated AFTER UPDATE OF text, title, sourceName ON clip BEGIN
            INSERT INTO clip_search(clip_search, rowid, text, title, sourceName)
            VALUES ('delete', old.pk, old.text, old.title, old.sourceName);
            INSERT INTO clip_search(rowid, text, title, sourceName) VALUES (new.pk, new.text, new.title, new.sourceName);
        END;
        """
    private static let version4 = """
        ALTER TABLE connection ADD COLUMN account TEXT;
        ALTER TABLE connection ADD COLUMN toolKey TEXT;
        -- Every `toolKey` ever given. One is not given again after its connection is gone.
        CREATE TABLE used_tool_key (key TEXT PRIMARY KEY) WITHOUT ROWID;

        -- A calendar that was signed in to here, without the servers of `connection`. Its tokens are in the keychain.
        CREATE TABLE calendar_account (
            pk INTEGER PRIMARY KEY,
            id BLOB NOT NULL UNIQUE,
            route TEXT NOT NULL,
            name TEXT NOT NULL,
            createdAt REAL NOT NULL
        );

        -- What the person did on the widgets of a conversation: a `WidgetDeed`.
        CREATE TABLE deed (
            pk INTEGER PRIMARY KEY,
            conversationID BLOB NOT NULL REFERENCES conversation(id) ON DELETE CASCADE,
            deed TEXT NOT NULL
        );
        CREATE INDEX deed_order ON deed(conversationID);

        -- The picture is in `Clips/<id>/`, and leaves with the clip.
        CREATE TABLE link_preview (
            clipID BLOB PRIMARY KEY REFERENCES clip(id) ON DELETE CASCADE,
            title TEXT,
            summary TEXT,
            siteName TEXT,
            hasImage INTEGER NOT NULL,
            fetchedAt REAL NOT NULL
        ) WITHOUT ROWID;

        CREATE TABLE term (
            pk INTEGER PRIMARY KEY,
            id BLOB NOT NULL UNIQUE,
            term TEXT NOT NULL,
            meaning TEXT NOT NULL,
            sounds TEXT NOT NULL,
            projectID BLOB REFERENCES project(id) ON DELETE CASCADE,
            createdAt REAL NOT NULL
        );
        CREATE TABLE memory (
            pk INTEGER PRIMARY KEY,
            id BLOB NOT NULL UNIQUE,
            text TEXT NOT NULL,
            projectID BLOB REFERENCES project(id) ON DELETE CASCADE,
            conversationID BLOB REFERENCES conversation(id) ON DELETE SET NULL,
            createdAt REAL NOT NULL,
            updatedAt REAL NOT NULL
        );
        CREATE TABLE knowledge (
            pk INTEGER PRIMARY KEY,
            id BLOB NOT NULL UNIQUE,
            kind TEXT NOT NULL,
            title TEXT NOT NULL,
            url TEXT,
            -- As the person wrote it. Of files and folders only the passages are kept.
            text TEXT,
            projectID BLOB REFERENCES project(id) ON DELETE CASCADE,
            state TEXT NOT NULL,
            skippedCount INTEGER NOT NULL,
            createdAt REAL NOT NULL,
            updatedAt REAL NOT NULL
        );
        -- One file of a source, to read again only what changed. Also those that could not be read, or they would be tried each time.
        CREATE TABLE knowledge_file (
            pk INTEGER PRIMARY KEY,
            sourceID BLOB NOT NULL REFERENCES knowledge(id) ON DELETE CASCADE,
            path TEXT NOT NULL,
            modifiedAt REAL,
            byteCount INTEGER NOT NULL,
            -- `KnowledgeSource.Problem`
            problem TEXT,
            UNIQUE (sourceID, path)
        );
        CREATE TABLE passage (
            pk INTEGER PRIMARY KEY,
            fileID INTEGER NOT NULL REFERENCES knowledge_file(pk) ON DELETE CASCADE,
            place TEXT,
            text TEXT NOT NULL,
            -- The names of what it is in, which are only searched.
            subject TEXT NOT NULL
        );
        CREATE INDEX passage_file ON passage(fileID);
        CREATE VIRTUAL TABLE passage_search USING fts5(
            text, subject, content='passage', content_rowid='pk',
            tokenize='unicode61 remove_diacritics 2', prefix='1 2 3'
        );
        CREATE TRIGGER passage_inserted AFTER INSERT ON passage BEGIN
            INSERT INTO passage_search(rowid, text, subject) VALUES (new.pk, new.text, new.subject);
        END;
        CREATE TRIGGER passage_deleted AFTER DELETE ON passage BEGIN
            INSERT INTO passage_search(passage_search, rowid, text, subject) VALUES ('delete', old.pk, old.text, old.subject);
        END;
        """

    // `event` is a `LinkedEvent`. Its id is also in a column, to find what belongs to an event and to its series.
    private static let version6 = """
        ALTER TABLE meeting ADD COLUMN event TEXT;
        ALTER TABLE meeting ADD COLUMN language TEXT;
        ALTER TABLE note ADD COLUMN event TEXT;
        CREATE INDEX meeting_event ON meeting(calendarEventID) WHERE calendarEventID IS NOT NULL;
        """
}
