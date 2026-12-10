<?php

use App\Http\Controllers\Admin\AuthController;
use App\Http\Controllers\Admin\GateController;
use App\Http\Controllers\Admin\ReservationReportController;
use App\Http\Controllers\Admin\SecurityReportController;
use App\Http\Controllers\Admin\SensorDashboardController;
use Illuminate\Support\Facades\Route;

// Pengunjung dan staf lapangan memakai aplikasi HP; web hanya untuk admin.
Route::redirect('/', '/admin');

Route::prefix('admin')->name('admin.')->group(function () {
    Route::middleware('guest')->group(function () {
        Route::get('/login', [AuthController::class, 'create'])->name('login');
        Route::post('/login', [AuthController::class, 'store'])->middleware('throttle:5,1');
    });

    Route::middleware('auth')->group(function () {
        Route::middleware('role:admin')->group(function () {
            Route::get('/', SensorDashboardController::class)->name('dashboard');
            Route::get('/laporan', ReservationReportController::class)->name('reports');
        });

        Route::middleware('role:admin,petugas')->group(function () {
            Route::get('/gerbang', [GateController::class, 'show'])->name('gate');
            Route::post('/gerbang', [GateController::class, 'scan'])->name('gate.scan');
        });

        Route::middleware('role:admin,security')->prefix('security')->name('security')->controller(SecurityReportController::class)->group(function () {
            Route::get('/', 'index');
            Route::post('/{report}/tangani', 'handle')->name('.handle');
            Route::post('/{report}/selesai', 'resolve')->name('.resolve');
        });

        Route::post('/logout', [AuthController::class, 'destroy'])->name('logout');
    });
});
