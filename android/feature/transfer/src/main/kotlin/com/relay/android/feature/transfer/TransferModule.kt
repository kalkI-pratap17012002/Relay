package com.relay.android.feature.transfer

import dagger.hilt.InstallIn
import dagger.hilt.components.SingletonComponent
import dagger.Module

/**
 * All transfer-engine classes (TransferManager, ChunkWriter, ResumeState, DownloadsSaver) use
 * constructor injection directly, so no explicit bindings are required here. This module is kept
 * as an anchor point for future @Provides/@Binds additions.
 */
@Module
@InstallIn(SingletonComponent::class)
object TransferModule
