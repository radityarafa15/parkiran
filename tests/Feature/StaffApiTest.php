<?php

namespace Tests\Feature;

use App\Models\Reservation;
use App\Models\Slot;
use App\Models\SlotReport;
use App\Models\User;
use App\Services\ReservationService;
use Illuminate\Foundation\Testing\RefreshDatabase;
use Tests\TestCase;

class StaffApiTest extends TestCase
{
    use RefreshDatabase;

    private function tokenFor(User $user): array
    {
        return ['Authorization' => 'Bearer '.$user->issueApiToken()];
    }

    private function paidReservation(): Reservation
    {
        $service = app(ReservationService::class);

        return $service->pay($service->reserve(Slot::factory()->available()->create(), 'Rafa', 'B 1234 XYZ'));
    }

    public function test_staff_log_in_with_email_and_password(): void
    {
        $officer = User::factory()->gateOfficer()->create(['email' => 'gerbang@mall.test']);

        $this->postJson('/api/staff/login', ['email' => 'gerbang@mall.test', 'password' => 'salah'])
            ->assertStatus(422)
            ->assertJsonPath('message', 'Email atau kata sandi salah.');

        $token = $this->postJson('/api/staff/login', ['email' => 'gerbang@mall.test', 'password' => 'password'])
            ->assertOk()
            ->assertJsonPath('data.user.role', User::GATE)
            ->json('data.token');

        // Yang disimpan hanya hash-nya, bukan token aslinya.
        $this->assertSame(hash('sha256', $token), $officer->fresh()->api_token);

        $this->getJson('/api/staff/me', ['Authorization' => "Bearer {$token}"])
            ->assertOk()
            ->assertJsonPath('data.email', 'gerbang@mall.test');
    }

    public function test_requests_without_a_valid_token_are_refused(): void
    {
        $this->getJson('/api/staff/me')->assertStatus(401);
        $this->getJson('/api/staff/me', ['Authorization' => 'Bearer ngasal'])
            ->assertStatus(401)
            ->assertJsonPath('message', 'Sesi staf berakhir. Silakan masuk lagi.');
    }

    public function test_logout_revokes_the_token(): void
    {
        $headers = $this->tokenFor(User::factory()->gateOfficer()->create());

        $this->postJson('/api/staff/logout', [], $headers)->assertOk();
        $this->app['auth']->forgetGuards();
        $this->getJson('/api/staff/me', $headers)->assertStatus(401);
    }

    public function test_gate_officer_scans_entry_then_exit_and_a_reused_qr_is_rejected(): void
    {
        $reservation = $this->paidReservation();
        $headers = $this->tokenFor(User::factory()->gateOfficer()->create());

        $this->postJson('/api/staff/gate/scan', ['code' => strtolower($reservation->code), 'direction' => 'masuk'], $headers)
            ->assertOk()
            ->assertJsonPath('data.code', $reservation->code)
            ->assertJsonPath('message', fn ($m) => str_starts_with($m, 'Silakan masuk'));

        $this->postJson('/api/staff/gate/scan', ['code' => $reservation->code, 'direction' => 'masuk'], $headers)
            ->assertStatus(409)
            ->assertJsonPath('message', fn ($m) => str_contains($m, 'QR sudah dipakai'));

        $this->postJson('/api/staff/gate/scan', ['code' => $reservation->code, 'direction' => 'keluar'], $headers)
            ->assertOk()
            ->assertJsonPath('message', fn ($m) => str_contains($m, 'Biaya parkir'));

        $this->postJson('/api/staff/gate/scan', ['code' => 'PRK-NGASAL', 'direction' => 'masuk'], $headers)
            ->assertStatus(409)
            ->assertJsonPath('message', 'Kode PRK-NGASAL tidak dikenal. Jangan buka palang.');
    }

    public function test_each_role_only_reaches_its_own_screen(): void
    {
        $security = $this->tokenFor(User::factory()->security()->create());
        $officer = $this->tokenFor(User::factory()->gateOfficer()->create());
        $admin = $this->tokenFor(User::factory()->create());

        $this->postJson('/api/staff/gate/scan', ['code' => 'X', 'direction' => 'masuk'], $security)
            ->assertStatus(403)
            ->assertJsonPath('message', 'Akunmu tidak punya akses ke fitur ini.');
        $this->getJson('/api/staff/reports', $officer)->assertStatus(403);

        $this->getJson('/api/staff/reports', $admin)->assertOk();
        $this->postJson('/api/staff/gate/scan', ['code' => 'X', 'direction' => 'masuk'], $admin)->assertStatus(409);
    }

    public function test_security_lists_handles_and_resolves_reports(): void
    {
        $reservation = $this->paidReservation();
        $report = app(ReservationService::class)->report($reservation, SlotReport::BLOCKED, 'Ada troli di slot');
        $guard = User::factory()->security()->create(['name' => 'Pak Budi']);
        $headers = $this->tokenFor($guard);

        $this->getJson('/api/staff/reports', $headers)
            ->assertOk()
            ->assertJsonCount(1, 'data.open')
            ->assertJsonPath('data.open.0.reporter_plate', $reservation->plate_number)
            ->assertJsonPath('data.open.0.reservation_code', $reservation->code)
            ->assertJsonCount(0, 'data.done');

        $this->postJson("/api/staff/reports/{$report->id}/handle", [], $headers)
            ->assertOk()
            ->assertJsonPath('data.status', SlotReport::HANDLING)
            ->assertJsonPath('data.handler', 'Pak Budi');

        $this->postJson("/api/staff/reports/{$report->id}/resolve", [], $headers)
            ->assertOk()
            ->assertJsonPath('data.status', SlotReport::DONE);

        $this->getJson('/api/staff/reports', $headers)
            ->assertJsonCount(0, 'data.open')
            ->assertJsonCount(1, 'data.done');
    }
}
