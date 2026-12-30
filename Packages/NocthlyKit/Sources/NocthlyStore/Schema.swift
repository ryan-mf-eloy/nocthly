import Foundation
import GRDB

/// Released migrations never change. Add a new one instead.
enum Schema {
    static var migrator: DatabaseMigrator {
        var migrator = DatabaseMigrator()
        migrator.registerMigration("1") { try $0.execute(sql: version1) }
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
}
