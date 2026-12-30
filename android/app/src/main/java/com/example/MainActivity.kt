package com.example

import android.os.Bundle
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.activity.viewModels
import androidx.compose.runtime.getValue
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.example.ui.AnimeStreamApp
import com.example.ui.MainViewModel
import com.example.ui.theme.AnimeStreamTheme

class MainActivity : ComponentActivity() {
    private val viewModel: MainViewModel by viewModels {
        val app = application as AnimeStreamApplication
        MainViewModel.Factory(app.container.repository)
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        enableEdgeToEdge()
        setContent {
            val settings by viewModel.settings.collectAsStateWithLifecycle()
            AnimeStreamTheme(
                themeMode = settings.themeMode,
                animationsEnabled = settings.animationsEnabled
            ) {
                AnimeStreamApp(vm = viewModel)
            }
        }
    }
}
