<?php

use App\Http\Controllers\Api\FloorController;
use App\Http\Controllers\Api\ReservationController;
use App\Http\Controllers\Api\SensorReadingController;
use App\Http\Controllers\Api\StaffController;
use App\Http\Middleware\EnsureSensorToken;
use Illuminate\Support\Facades\Route;

Route::get('/realtime', [FloorController::class, 'realtime']);
Route::get('/floors', [FloorController::class, 'index']);
Route::get('/floor-plan', [FloorController::class, 'plan']);
Route::get('/floors/{floor}', [FloorController::class, 'show']);
Route::get('/floors/{floor}/slots', [FloorController::class, 'slots']);

Route::post('/reservations', [ReservationController::class, 'store'])->middleware('throttle:10,1');
Route::get('/reservations/{reservation}', [ReservationController::class, 'show']);
Route::get('/reservations/{reservation}/qr.svg', [ReservationController::class, 'qr'])->name('reservations.qr');
Route::post('/reservations/{reservation}/pay', [ReservationController::class, 'pay']);
Route::post('/reservations/{reservation}/cancel', [ReservationController::class, 'cancel']);
Route::post('/reservations/{reservation}/reports', [ReservationController::class, 'report'])->middleware('throttle:5,1');

Route::post('/sensor-readings', [SensorReadingController::class, 'store'])
    ->middleware([EnsureSensorToken::class, 'throttle:600,1']);

// Aplikasi HP staf. Token dari /staff/login dikirim sebagai "Authorization: Bearer ...".
Route::prefix('staff')->controller(StaffController::class)->group(function () {
    Route::post('/login', 'login')->middleware('throttle:5,1');

    Route::middleware('staff.token')->group(function () {
        Route::get('/me', 'me');
        Route::post('/logout', 'logout');
    });

    Route::post('/gate/scan', 'scan')->middleware(['staff.token:admin,petugas', 'throttle:120,1']);

    Route::middleware('staff.token:admin,security')->group(function () {
        Route::get('/reports', 'reports');
        Route::post('/reports/{report}/handle', 'handle');
        Route::post('/reports/{report}/resolve', 'resolve');
    });
});
