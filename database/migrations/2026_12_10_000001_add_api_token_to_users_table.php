<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

return new class extends Migration
{
    public function up(): void
    {
        // Token login aplikasi HP staf (petugas gerbang, security). Hanya hash-nya
        // yang disimpan; satu akun satu HP, login baru mengganti token lama.
        Schema::table('users', function (Blueprint $table) {
            $table->string('api_token', 64)->nullable()->unique();
        });
    }

    public function down(): void
    {
        Schema::table('users', function (Blueprint $table) {
            $table->dropUnique(['api_token']);
            $table->dropColumn('api_token');
        });
    }
};
