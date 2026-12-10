<?php

namespace Tests\Feature;

use App\Models\Reservation;
use App\Models\Slot;
use App\Models\User;
use App\Services\ReservationService;
use Illuminate\Foundation\Testing\RefreshDatabase;
use Tests\TestCase;

class FrontendPagesTest extends TestCase
{
    use RefreshDatabase;

    private int $plates = 0;

    /** Tiap reservasi memakai plat berbeda: satu plat hanya boleh satu reservasi aktif. */
    private function reservation(): Reservation
    {
        return app(ReservationService::class)->reserve(Slot::factory()->available()->create(), 'Rafa', 'B '.++$this->plates.' RF');
    }

    public function test_reservation_api_gives_the_deadline_for_the_app_countdown(): void
    {
        $reservation = $this->reservation();

        $this->getJson("/api/reservations/{$reservation->code}")
            ->assertJsonPath('data.pay_before', $reservation->pay_before->toIso8601String());

        app(ReservationService::class)->pay($reservation);

        $this->getJson("/api/reservations/{$reservation->code}")
            ->assertJsonPath('data.expires_at', $reservation->fresh()->expires_at->toIso8601String());
    }

    public function test_report_sums_admin_fees_and_forfeits(): void
    {
        $service = app(ReservationService::class);
        $service->checkIn($service->pay($this->reservation()));
        $service->checkOut($service->checkIn($service->pay($this->reservation())));
        $service->pay($forfeited = $this->reservation());
        $this->reservation();

        $this->get('/admin/laporan')->assertRedirect('/admin/login');

        $this->travel(3)->hours();
        $this->actingAs(User::factory()->create())
            ->get('/admin/laporan?hari=7')
            ->assertOk()
            ->assertSee('Rp30.000')
            ->assertSee('dari 3 reservasi dibayar')
            ->assertSee('1 batal karena tidak dibayar')
            ->assertSee('33% dari yang dibayar')
            ->assertSee('Pendapatan biaya parkir</span><span class="big">Rp5.000</span>', false)
            ->assertSee('Sedang parkir sekarang</span><span class="big">1</span>', false)
            ->assertSee($forfeited->code);
    }

    public function test_gate_page_offers_camera_scanning(): void
    {
        $this->actingAs(User::factory()->create())
            ->get('/admin/gerbang')
            ->assertOk()
            ->assertSee('Scan pakai kamera')
            ->assertSee('/vendor/jsqr-1.4.0.js');
        $this->assertFileExists(public_path('vendor/jsqr-1.4.0.js'));
    }
}
