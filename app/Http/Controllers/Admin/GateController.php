<?php

namespace App\Http\Controllers\Admin;

use App\Exceptions\ReservationException;
use App\Http\Controllers\Controller;
use App\Models\Reservation;
use App\Services\GateScanner;
use Illuminate\Http\RedirectResponse;
use Illuminate\Http\Request;
use Illuminate\View\View;

/**
 * Halaman petugas gerbang. Scanner QR USB bekerja seperti keyboard: mengetik
 * kode reservasi lalu Enter, jadi cukup satu kolom isian yang selalu fokus.
 */
class GateController extends Controller
{
    public function show(Request $request): View
    {
        $direction = $request->query('arah') === 'keluar' ? 'keluar' : 'masuk';

        return view('admin.gate', [
            'direction' => $direction,
            'waiting' => Reservation::with('slot.floor')
                ->where('status', $direction === 'masuk' ? Reservation::PAID : Reservation::PARKED)
                ->when($direction === 'masuk', fn ($q) => $q->where('expires_at', '>', now()))
                ->orderBy($direction === 'masuk' ? 'expires_at' : 'checked_in_at')
                ->limit(50)
                ->get(),
        ]);
    }

    public function scan(Request $request, GateScanner $scanner): RedirectResponse
    {
        $data = $request->validate([
            'code' => ['required', 'string', 'max:32'],
            'arah' => ['required', 'in:masuk,keluar'],
        ]);

        $back = redirect()->route('admin.gate', ['arah' => $data['arah']]);

        try {
            $result = $scanner->scan($data['code'], $data['arah']);
        } catch (ReservationException $e) {
            return $back->with('error', $e->getMessage());
        }

        return $back->with('status', $result['message']);
    }
}
