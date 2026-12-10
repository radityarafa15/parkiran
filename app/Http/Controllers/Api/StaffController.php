<?php

namespace App\Http\Controllers\Api;

use App\Exceptions\ReservationException;
use App\Http\Controllers\Controller;
use App\Models\SlotReport;
use App\Models\User;
use App\Services\GateScanner;
use App\Services\ReservationService;
use Illuminate\Http\JsonResponse;
use Illuminate\Http\Request;
use Illuminate\Support\Facades\Hash;

/**
 * API untuk aplikasi HP staf: petugas gerbang memindai QR, security menangani
 * laporan pengunjung. Admin boleh keduanya.
 */
class StaffController extends Controller
{
    public function login(Request $request): JsonResponse
    {
        $data = $request->validate([
            'email' => ['required', 'email'],
            'password' => ['required', 'string'],
        ]);

        $user = User::where('email', $data['email'])->first();

        if ($user === null || ! Hash::check($data['password'], $user->password)) {
            return response()->json(['message' => 'Email atau kata sandi salah.'], 422);
        }

        return response()->json(['data' => ['token' => $user->issueApiToken(), 'user' => $user->toApiArray()]]);
    }

    public function me(Request $request): JsonResponse
    {
        return response()->json(['data' => $request->user()->toApiArray()]);
    }

    public function logout(Request $request): JsonResponse
    {
        $request->user()->forceFill(['api_token' => null])->save();

        return response()->json(['data' => null]);
    }

    public function scan(Request $request, GateScanner $scanner): JsonResponse
    {
        $data = $request->validate([
            'code' => ['required', 'string', 'max:32'],
            'direction' => ['required', 'in:'.GateScanner::ENTRY.','.GateScanner::EXIT],
        ]);

        try {
            $result = $scanner->scan($data['code'], $data['direction']);
        } catch (ReservationException $e) {
            return response()->json(['message' => $e->getMessage()], 409);
        }

        return response()->json([
            'message' => $result['message'],
            'data' => $result['reservation']->toApiArray(),
        ]);
    }

    public function reports(): JsonResponse
    {
        $with = ['reservation', 'slot.floor', 'replacementSlot', 'handler'];

        $open = SlotReport::with($with)
            ->where('status', '!=', SlotReport::DONE)
            ->orderByRaw('CASE WHEN status = ? THEN 0 ELSE 1 END', [SlotReport::NEW])
            ->oldest('id')
            ->get();

        $done = SlotReport::with($with)
            ->where('status', SlotReport::DONE)
            ->latest('resolved_at')
            ->limit(20)
            ->get();

        return response()->json(['data' => [
            'open' => $open->map->toStaffArray()->values(),
            'done' => $done->map->toStaffArray()->values(),
        ]]);
    }

    public function handle(Request $request, SlotReport $report, ReservationService $service): JsonResponse
    {
        $service->startHandling($report, $request->user());

        return response()->json(['data' => $report->fresh(['reservation', 'slot.floor', 'replacementSlot', 'handler'])->toStaffArray()]);
    }

    public function resolve(Request $request, SlotReport $report, ReservationService $service): JsonResponse
    {
        $service->resolve($report, $request->user());

        return response()->json(['data' => $report->fresh(['reservation', 'slot.floor', 'replacementSlot', 'handler'])->toStaffArray()]);
    }
}
