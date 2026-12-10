<?php

namespace App\Services;

use App\Exceptions\ReservationException;
use App\Models\Reservation;
use Illuminate\Support\Str;

/**
 * Scan QR di gerbang masuk atau keluar. Dipakai halaman web admin dan
 * aplikasi HP petugas, jadi pesannya sama di keduanya.
 */
class GateScanner
{
    public const ENTRY = 'masuk';

    public const EXIT = 'keluar';

    public function __construct(private ReservationService $service) {}

    /**
     * @return array{reservation: Reservation, message: string}
     *
     * @throws ReservationException kode tidak dikenal, hangus, dibatalkan, atau sudah dipakai
     */
    public function scan(string $code, string $direction): array
    {
        $code = Str::upper(trim($code));
        $reservation = Reservation::with('slot.floor')->where('code', $code)->first();

        if ($reservation === null) {
            throw new ReservationException("Kode {$code} tidak dikenal. Jangan buka palang.");
        }

        if ($direction === self::ENTRY) {
            $this->service->checkIn($reservation);
            $message = "Silakan masuk. {$reservation->plate_number} menuju slot {$reservation->slot->code} ({$reservation->slot->floor->name}). Jam parkir mulai {$reservation->checked_in_at->timezone('Asia/Jakarta')->format('H:i')} WIB.";
        } else {
            $this->service->checkOut($reservation);
            $message = "Silakan keluar. {$reservation->plate_number} parkir ".Reservation::formatDuration($reservation->parkedMinutes())
                ." ({$reservation->parkedHours()} jam × ".Reservation::formatRupiah(config('parkir.hourly_rate'))
                .'). Biaya parkir: '.Reservation::formatRupiah($reservation->parking_fee).'.';
        }

        return ['reservation' => $reservation, 'message' => $message];
    }
}
