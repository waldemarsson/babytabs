using System;
using Microsoft.EntityFrameworkCore.Migrations;

#nullable disable

namespace BabyTabs.Infrastructure.Migrations
{
    /// <inheritdoc />
    public partial class AddDevelopmentLeaps : Migration
    {
        /// <inheritdoc />
        protected override void Up(MigrationBuilder migrationBuilder)
        {
            migrationBuilder.AddColumn<bool>(
                name: "TrackLeaps",
                table: "Households",
                type: "INTEGER",
                nullable: false,
                defaultValue: true);

            migrationBuilder.AddColumn<DateOnly>(
                name: "DueDate",
                table: "Babies",
                type: "TEXT",
                nullable: true);

            migrationBuilder.CreateTable(
                name: "BabyLeapMarks",
                columns: table => new
                {
                    Id = table.Column<Guid>(type: "TEXT", nullable: false),
                    BabyId = table.Column<Guid>(type: "TEXT", nullable: false),
                    LeapNumber = table.Column<int>(type: "INTEGER", nullable: false),
                    Mark = table.Column<string>(type: "TEXT", nullable: false),
                    MarkedAt = table.Column<long>(type: "INTEGER", nullable: false),
                    MarkedByUserId = table.Column<Guid>(type: "TEXT", nullable: false)
                },
                constraints: table =>
                {
                    table.PrimaryKey("PK_BabyLeapMarks", x => x.Id);
                    table.ForeignKey(
                        name: "FK_BabyLeapMarks_Babies_BabyId",
                        column: x => x.BabyId,
                        principalTable: "Babies",
                        principalColumn: "Id",
                        onDelete: ReferentialAction.Cascade);
                    table.ForeignKey(
                        name: "FK_BabyLeapMarks_Users_MarkedByUserId",
                        column: x => x.MarkedByUserId,
                        principalTable: "Users",
                        principalColumn: "Id",
                        onDelete: ReferentialAction.Restrict);
                });

            migrationBuilder.CreateIndex(
                name: "IX_BabyLeapMarks_BabyId_LeapNumber",
                table: "BabyLeapMarks",
                columns: new[] { "BabyId", "LeapNumber" },
                unique: true);

            migrationBuilder.CreateIndex(
                name: "IX_BabyLeapMarks_MarkedByUserId",
                table: "BabyLeapMarks",
                column: "MarkedByUserId");
        }

        /// <inheritdoc />
        protected override void Down(MigrationBuilder migrationBuilder)
        {
            migrationBuilder.DropTable(
                name: "BabyLeapMarks");

            migrationBuilder.DropColumn(
                name: "TrackLeaps",
                table: "Households");

            migrationBuilder.DropColumn(
                name: "DueDate",
                table: "Babies");
        }
    }
}
