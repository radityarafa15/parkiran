<?php

namespace App\Http\Middleware;

use App\Models\User;
use Closure;
use Illuminate\Http\Request;
use Illuminate\Support\Facades\Auth;
use Symfony\Component\HttpFoundation\Response;

/**
 * Aplikasi HP staf mengirim "Authorization: Bearer <token>" dari /api/staff/login.
 * Dengan argumen peran (staff.token:admin,petugas) hanya peran itu yang boleh.
 */
class AuthenticateStaffToken
{
    public function handle(Request $request, Closure $next, string ...$roles): Response
    {
        $user = User::findByApiToken($request->bearerToken());

        if ($user === null) {
            return response()->json(['message' => 'Sesi staf berakhir. Silakan masuk lagi.'], 401);
        }

        if ($roles !== [] && ! $user->hasRole(...$roles)) {
            return response()->json(['message' => 'Akunmu tidak punya akses ke fitur ini.'], 403);
        }

        Auth::setUser($user);

        return $next($request);
    }
}
