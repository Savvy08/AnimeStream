package com.example.data.local

import android.content.Context
import androidx.room.Dao
import androidx.room.Database
import androidx.room.Embedded
import androidx.room.Entity
import androidx.room.Insert
import androidx.room.OnConflictStrategy
import androidx.room.PrimaryKey
import androidx.room.Query
import androidx.room.Relation
import androidx.room.Room
import androidx.room.RoomDatabase
import androidx.room.Transaction
import com.example.data.model.TorrentFileStat
import com.example.data.model.TorrentRecord
import com.example.data.model.WatchStatus
import com.example.data.model.YummyLibraryEntry
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.map

@Entity(tableName = "yummy_entries")
data class YummyEntryEntity(
    @PrimaryKey val id: Int,
    val title: String,
    val originalTitle: String,
    val posterUrl: String?,
    val score: Double?,
    val year: String?,
    val status: String,
    val watchedEpisodes: Int,
    val totalEpisodes: Int?,
    val updatedAtMillis: Long
) {
    fun toModel(): YummyLibraryEntry = YummyLibraryEntry(
        id = id,
        title = title,
        originalTitle = originalTitle,
        posterUrl = posterUrl,
        score = score,
        year = year,
        status = WatchStatus.fromRaw(status),
        watchedEpisodes = watchedEpisodes,
        totalEpisodes = totalEpisodes,
        updatedAtMillis = updatedAtMillis
    )

    companion object {
        fun fromModel(entry: YummyLibraryEntry): YummyEntryEntity = YummyEntryEntity(
            id = entry.id,
            title = entry.title,
            originalTitle = entry.originalTitle,
            posterUrl = entry.posterUrl,
            score = entry.score,
            year = entry.year,
            status = entry.status.rawValue,
            watchedEpisodes = entry.watchedEpisodes,
            totalEpisodes = entry.totalEpisodes,
            updatedAtMillis = entry.updatedAtMillis
        )
    }
}

@Entity(tableName = "torrents")
data class TorrentEntity(
    @PrimaryKey val hash: String,
    val title: String,
    val posterUrl: String?,
    val source: String,
    val magnet: String,
    val status: String,
    val selectedFileId: Int?,
    val watchedEpisodesCsv: String,
    val resumeSeconds: Int,
    val lastWatchedFileId: Int?,
    val updatedAtMillis: Long,
    val statPeers: Int,
    val statSeeders: Int,
    val statBytesLoaded: Long,
    val statTotalSize: Long
)

@Entity(
    tableName = "torrent_files",
    primaryKeys = ["torrentHash", "fileId"]
)
data class TorrentFileEntity(
    val torrentHash: String,
    val fileId: Int,
    val path: String,
    val length: Long,
    val durationSeconds: Double?
) {
    fun toModel(): TorrentFileStat = TorrentFileStat(
        id = fileId,
        path = path,
        length = length,
        durationSeconds = durationSeconds
    )
}

data class TorrentWithFiles(
    @Embedded val torrent: TorrentEntity,
    @Relation(
        parentColumn = "hash",
        entityColumn = "torrentHash"
    )
    val files: List<TorrentFileEntity>
) {
    fun toModel(): TorrentRecord = TorrentRecord(
        hash = torrent.hash,
        title = torrent.title,
        posterUrl = torrent.posterUrl,
        source = torrent.source,
        magnet = torrent.magnet,
        status = WatchStatus.fromRaw(torrent.status),
        selectedFileId = torrent.selectedFileId,
        watchedEpisodes = torrent.watchedEpisodesCsv
            .split(',')
            .mapNotNull { it.trim().toIntOrNull() }
            .toSet(),
        resumeSeconds = torrent.resumeSeconds,
        lastWatchedFileId = torrent.lastWatchedFileId,
        files = files.map { it.toModel() },
        updatedAtMillis = torrent.updatedAtMillis,
        statPeers = torrent.statPeers,
        statSeeders = torrent.statSeeders,
        statBytesLoaded = torrent.statBytesLoaded,
        statTotalSize = torrent.statTotalSize
    )
}

@Dao
interface YummyEntryDao {
    @Query("SELECT * FROM yummy_entries ORDER BY updatedAtMillis DESC")
    fun observeAll(): Flow<List<YummyEntryEntity>>

    @Insert(onConflict = OnConflictStrategy.REPLACE)
    suspend fun upsert(entry: YummyEntryEntity)

    @Insert(onConflict = OnConflictStrategy.REPLACE)
    suspend fun upsertAll(entries: List<YummyEntryEntity>)

    @Query("DELETE FROM yummy_entries WHERE id = :id")
    suspend fun deleteById(id: Int)

    @Query("DELETE FROM yummy_entries")
    suspend fun clearAll()
}

@Dao
interface TorrentDao {
    @Transaction
    @Query("SELECT * FROM torrents ORDER BY updatedAtMillis DESC")
    fun observeAllWithFiles(): Flow<List<TorrentWithFiles>>

    @Insert(onConflict = OnConflictStrategy.REPLACE)
    suspend fun upsertTorrent(entity: TorrentEntity)

    @Insert(onConflict = OnConflictStrategy.REPLACE)
    suspend fun upsertFiles(files: List<TorrentFileEntity>)

    @Query("DELETE FROM torrent_files WHERE torrentHash = :hash")
    suspend fun deleteFilesForTorrent(hash: String)

    @Query("DELETE FROM torrents WHERE hash = :hash")
    suspend fun deleteTorrent(hash: String)

    @Query("DELETE FROM torrents")
    suspend fun clearTorrents()

    @Query("DELETE FROM torrent_files")
    suspend fun clearFiles()

    @Transaction
    suspend fun saveTorrentRecord(record: TorrentRecord) {
        val entity = TorrentEntity(
            hash = record.hash,
            title = record.title,
            posterUrl = record.posterUrl,
            source = record.source,
            magnet = record.magnet,
            status = record.status.rawValue,
            selectedFileId = record.selectedFileId,
            watchedEpisodesCsv = record.watchedEpisodes.sorted().joinToString(","),
            resumeSeconds = record.resumeSeconds,
            lastWatchedFileId = record.lastWatchedFileId,
            updatedAtMillis = record.updatedAtMillis,
            statPeers = record.statPeers,
            statSeeders = record.statSeeders,
            statBytesLoaded = record.statBytesLoaded,
            statTotalSize = record.statTotalSize
        )
        upsertTorrent(entity)
        if (record.files.isNotEmpty()) {
            deleteFilesForTorrent(record.hash)
            upsertFiles(
                record.files.map { f ->
                    TorrentFileEntity(
                        torrentHash = record.hash,
                        fileId = f.id,
                        path = f.path,
                        length = f.length,
                        durationSeconds = f.durationSeconds
                    )
                }
            )
        }
    }

    @Transaction
    suspend fun deleteFullTorrent(hash: String) {
        deleteFilesForTorrent(hash)
        deleteTorrent(hash)
    }

    @Transaction
    suspend fun replaceAll(records: List<TorrentRecord>) {
        clearFiles()
        clearTorrents()
        records.forEach { saveTorrentRecord(it) }
    }
}

@Database(
    entities = [YummyEntryEntity::class, TorrentEntity::class, TorrentFileEntity::class],
    version = 1,
    exportSchema = false
)
abstract class AppDatabase : RoomDatabase() {
    abstract fun yummyEntryDao(): YummyEntryDao
    abstract fun torrentDao(): TorrentDao

    fun observeYummyEntries(): Flow<List<YummyLibraryEntry>> =
        yummyEntryDao().observeAll().map { list -> list.map { it.toModel() } }

    fun observeTorrents(): Flow<List<TorrentRecord>> =
        torrentDao().observeAllWithFiles().map { list -> list.map { it.toModel() } }

    companion object {
        fun build(context: Context): AppDatabase = Room.databaseBuilder(
            context.applicationContext,
            AppDatabase::class.java,
            "animestream.db"
        ).fallbackToDestructiveMigration(dropAllTables = true).build()
    }
}
